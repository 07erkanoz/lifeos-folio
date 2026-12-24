import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';

import '../../models/json_shape.dart';
import '../portal/case_sections.dart';
import '../portal/observed.dart' show caseKey;
import '../portal/portal_channel.dart';
import '../portal/hearing_sync.dart' show hearingsAhead;
import '../portal/portal_database.dart';
import '../portal/portal_hearing.dart';
import '../portal/portal_sync.dart';
import '../portal/uyap_notice.dart';
import '../uyap/uyap_case_store.dart';
import 'remote_log.dart';

/// Senkron's "UYAP verileri": what one of the person's own devices read of
/// UYAP, given to the others, so that UYAP is asked once for all of them.
///
/// Each sync sends only a summary: a digest of each case kept, when each
/// case's list was fetched, which notifications are kept, a digest of the
/// coming hearings, and when UYAP was last read. The other device asks for
/// what it lacks or has older, a part at a time, and takes it in by the
/// rules a portal's answer goes by: the newer of each field wins, nothing
/// is marked new. The times come last, with what they cover, so that the
/// other device's own reading waits as if it had read itself.
///
/// Only between one person's own devices, on their key's proof
/// (OfficeNetwork's vouched channel); never to the office.
class UyapOwnSync {
  UyapOwnSync({required this.database, this._store, required this.ask});

  final Future<PortalDatabase> Function() database;
  final UyapCaseStore? _store;
  UyapCaseStore get store => _store ?? UyapCaseStore.instance;

  /// Asks the own device [deviceId] for [body]; null when it did not answer.
  final Future<Map<String, Object?>?> Function(
    String deviceId,
    Map<String, Object?> body,
  )
  ask;

  /// What one own device asks another for, by this name.
  static const kind = 'uyap-al';

  /// The times taken over from another own device: when the whole portfolio
  /// was read, each channel's hearings, and the notifications.
  static const stamps = [
    'portfolio_at',
    'portfolio_web_only_at',
    'web_prosecutor_full_at',
    'web_enriched_at',
    'hearings_at:uyapMobile',
    'hearings_at:uyapWeb',
    'hearings_far_at:uyapMobile',
    'hearings_far_at:uyapWeb',
    PortalSync.noticesAtKey,
    'uyap_notice_mobile',
    'uyap_notice_web',
  ];

  /// The hearings given: a month back to three ahead, as UYAP is read: the
  /// last day whole, whatever the hour now.
  static ({DateTime from, DateTime to}) window(DateTime now) => (
    from: now.subtract(const Duration(days: 30)),
    to: DateTime(now.year, now.month, now.day + 91),
  );

  /// Those after [window], up to a year ahead: given apart, as a Folio from
  /// before them knows of [window]'s alone.
  static ({DateTime from, DateTime to}) farWindow(DateTime now) => (
    from: window(now).to,
    to: DateTime(now.year, now.month, now.day + hearingsAhead + 1),
  );

  // Small enough parts for a message of a megabyte, a case's long list of
  // documents and a notification's long body included.
  static const _casesAtOnce = 50, _recordsAtOnce = 3, _noticesAtOnce = 50;

  /// What the records of one answer come to at most, under the megabyte a
  /// message carries once sealed and in base64.
  static const _recordBytes = 600 * 1024;

  /// The records of one pack, before it is packed: a new one is not begun
  /// past this. Packed they come to a tenth of it or less, and a phone
  /// takes in as much at once without standing still for long.
  static const _packBytes = 2 * 1024 * 1024, _packRecords = 60;

  /// The longest piece of a pack in one message: well under a megabyte
  /// once sealed and in base64 (OfficeLink, and the relay).
  static const _pieceLength = 480 * 1024;

  /// How many asks one after another may come to nothing, a case at a
  /// time, before the device is taken for gone.
  static const _failsAtMost = 4;

  /// The records taken since Folio opened, by whose and which case: what
  /// was said there of its reading (merge).
  final _taken = <String, String>{};

  /// This device's summary, for another own device to compare.
  Future<Map<String, Object?>> summary(String deviceId) async {
    final db = await database();
    final hearings = _hearings(db);
    final fetched = await _fetched();
    return {
      'cihaz': deviceId,
      'damga': {for (final k in stamps) k: ?db.meta(k)},
      'davalar': db.caseDigests(),
      // The longest lists last: a Folio from before packs asks in this
      // order and stops at the first too long for a message.
      'kayitlar': {
        for (final e
            in fetched.entries.toList()
              ..sort((a, b) => a.value.length.compareTo(b.value.length)))
          e.key: e.value.at.toIso8601String(),
      },
      // Which sections were read when, apart: a section read on one device
      // is asked by the other though the latest time is the same.
      'bolumOzeti': {for (final e in fetched.entries) e.key: e.value.sections},
      'bildirimler': {
        for (final e in db.uyapNoticeKeys().entries) e.key: e.value,
      },
      'durusmalar': PortalDatabase.digestOf(jsonEncode(hearings)),
      'durusmalarUzak': PortalDatabase.digestOf(
        jsonEncode(_hearings(db, far: true)),
      ),
    };
  }

  List<Map<String, Object?>> _hearings(PortalDatabase db, {bool far = false}) {
    final now = DateTime.now();
    final w = far ? farWindow(now) : window(now);
    final list = [
      for (final h in db.hearings(from: w.from, to: w.to)) h.toJson(),
    ]..sort((a, b) => '${a['key']}'.compareTo('${b['key']}'));
    return list;
  }

  /// Takes in what another own device's [theirs] summary says it has newer
  /// or more. True when anything here changed.
  Future<bool> merge(Object? theirs) async {
    if (theirs is! Map || theirs['cihaz'] is! String) return false;
    final from = theirs['cihaz'] as String;
    final db = await database();
    var changed = false;
    var whole = true;

    Future<Map<String, Object?>?> asked(Map<String, Object?> body) async {
      final answer = await ask(from, body);
      if (answer == null) whole = false;
      return answer;
    }

    // Cases whose kept form differs: theirs taken in field by field.
    final mine = db.caseDigests();
    final cases = [
      for (final MapEntry(:key, :value)
          in ((theirs['davalar'] as Map?) ?? const {}).entries)
        if (mine['$key'] != '$value') '$key',
    ];
    for (var i = 0; i < cases.length; i += _casesAtOnce) {
      final answer = await asked({
        'parca': 'davalar',
        'anahtarlar': cases.sublist(i, _end(i, _casesAtOnce, cases.length)),
      });
      final got = answer?['davalar'];
      if (got is! List) {
        whole = false;
        continue;
      }
      final valid = [
        for (final c in got)
          if (c is Map && c.isNotEmpty) c.cast<String, Object?>(),
      ];
      if (valid.length < _end(i, _casesAtOnce, cases.length) - i) {
        whole = false;
      }
      if (db.adoptCases(valid) > 0) {
        changed = true;
      }
    }

    // Each case's list, where theirs was read later (its record or one of
    // its sections), or as late with other sections read.
    final fetched = await _fetched();
    final theirSections = (theirs['bolumOzeti'] as Map?) ?? const {};
    bool later(String key, DateTime at) {
      final mine = fetched[key];
      if (mine == null || at.isAfter(mine.at)) return true;
      return at.isAtSameMomentAs(mine.at) &&
          theirSections[key] != null &&
          '${theirSections[key]}' != mine.sections;
    }

    // What it says of a case's reading there: the same record is not asked
    // for twice, should the two never come to say the same of it; one
    // gone from here since is.
    String says(String key) =>
        '${((theirs['kayitlar'] as Map?) ?? const {})[key]}|'
        '${theirSections[key]}';

    final records = [
      for (final MapEntry(:key, :value)
          in ((theirs['kayitlar'] as Map?) ?? const {}).entries)
        if (DateTime.tryParse('$value') case final at?)
          if (later('$key', at) &&
              (!fetched.containsKey('$key') ||
                  _taken['$from|$key'] != says('$key')))
            '$key',
    ];
    // One case's record taken in: its key.
    Future<String> take(Map<String, Object?> json) async {
      final record = UyapCaseStore.keyOf(
        '${json['mahkeme'] ?? ''}',
        '${json['esas'] ?? ''}',
      );
      final key = caseKey('${json['esas'] ?? ''}', '${json['mahkeme'] ?? ''}');
      // Read later there, by its record or by its sections: its record is
      // taken whole with its sections. Not later: its sections only where
      // its record says what this one says, so that no section is said
      // read for data that is not here.
      final theirAt = _readAt(
        DateTime.tryParse('${json['cekildi'] ?? ''}'),
        json['bolumler'],
      );
      final mine = fetched[record];
      final newer =
          theirAt != null &&
          (mine == null ||
              theirAt.isAfter(mine.at) ||
              theirAt.isAtSameMomentAs(mine.at));
      final adopted = await store.adoptChecked(json, force: newer);
      final sameData =
          adopted == AdoptResult.kept ||
          (adopted == AdoptResult.older && await store.sameData(json));
      if (sameData) db.adoptSections(key, json['bolumler']);
      if (sameData) {
        // Read whole by the web there, as it says, as if here: not read
        // again here for it; also when only its sections came newer, the
        // record being the same. A device that does not say is not taken
        // at its data's word (money kept from before is no new reading).
        final at = _webReadWhole(db.sections(key));
        final mineAt = DateTime.tryParse(
          db.meta(PortalSync.webCheckedKey(key)) ?? '',
        );
        if (at != null && (mineAt == null || at.isAfter(mineAt))) {
          db.setMeta('case_checked:$key', at.toIso8601String());
          db.setMeta(PortalSync.webCheckedKey(key), at.toIso8601String());
          changed = true;
        }
      }
      switch (adopted) {
        case AdoptResult.kept:
          changed = true;
          // Its parties for the clients here too.
          if (await store.load(
                '${json['mahkeme'] ?? ''}',
                '${json['esas'] ?? ''}',
              )
              case final kept? when kept.parties.isNotEmpty) {
            db.saveCaseParties(key, kept.parties, source: 'uyap');
          }
        case AdoptResult.older:
          break;
        case AdoptResult.failed:
          whole = false;
      }
      if (adopted != AdoptResult.failed) {
        _taken['$from|$record'] = says(record);
      }
      return record;
    }

    final missing = await _askRecords(asked, records, take);
    if (missing > 0) whole = false;
    if (records.isNotEmpty) {
      unawaited(
        RemoteLog.note(
          'uyap ${RemoteLog.short(from)}: ${records.length - missing} / '
          '${records.length} dosya kaydı alındı',
        ),
      );
    }

    // Notifications not kept here, or read or unread there and not here.
    final kept = db.uyapNoticeKeys();
    final notices = [
      for (final MapEntry(:key, :value)
          in ((theirs['bildirimler'] as Map?) ?? const {}).entries)
        if (!kept.containsKey('$key') ||
            (value is bool && kept['$key'] != value))
          '$key',
    ];
    for (var i = 0; i < notices.length; i += _noticesAtOnce) {
      final answer = await asked({
        'parca': 'bildirimler',
        'anahtarlar': notices.sublist(
          i,
          _end(i, _noticesAtOnce, notices.length),
        ),
      });
      final got = answer?['bildirimler'];
      if (got is! List) {
        whole = false;
        continue;
      }
      final rows = [
        for (final r in got)
          if (r is Map) ?noticeFromJson(r.cast<String, Object?>()),
      ];
      if (rows.length < _end(i, _noticesAtOnce, notices.length) - i) {
        whole = false;
      }
      if (db.adoptUyapNotices(rows) > 0 || rows.isNotEmpty) changed = true;
    }

    final stamped = (theirs['damga'] as Map?) ?? const {};
    // The coming hearings, when theirs differ and one of the channels was
    // read later there than here, each channel's time against its own: an
    // older list would bring back a hearing taken off here since. A
    // hearing taken off goes only by a whole reading of the web portal's
    // today there, newer than this one's: as here, nothing else takes one
    // off.
    bool newerThere(String k) {
      final there = DateTime.tryParse('${stamped[k] ?? ''}');
      final here = DateTime.tryParse(db.meta(k) ?? '');
      return there != null && (here == null || there.isAfter(here));
    }

    for (final (part, at, far) in const [
      ('durusmalar', 'hearings_at', false),
      ('durusmalarUzak', 'hearings_far_at', true),
    ]) {
      if (!newerThere('$at:uyapMobile') && !newerThere('$at:uyapWeb')) {
        continue;
      }
      if (theirs[part] == null ||
          '${theirs[part]}' ==
              PortalDatabase.digestOf(jsonEncode(_hearings(db, far: far)))) {
        continue;
      }
      final got = (await asked({'parca': part}))?[part];
      if (got is! List) {
        whole = false;
        continue;
      }
      final now = DateTime.now();
      final theirWeb = DateTime.tryParse('${stamped['$at:uyapWeb'] ?? ''}');
      final removes =
          theirWeb != null &&
          _sameDay(theirWeb, now) &&
          newerThere('$at:uyapWeb');
      final w = far ? farWindow(now) : window(now);
      db.mergeHearings(
        removes ? PortalChannel.uyapWeb : PortalChannel.uyapMobile,
        w.from,
        // A Folio from before (it says nothing of the later ones) gives the
        // last day up to the hour alone: what it does not name of that day
        // is not taken off.
        far || theirs['durusmalarUzak'] != null
            ? w.to
            : DateTime(now.year, now.month, now.day + 90),
        [
          for (final h in got)
            if (h is Map) PortalHearing.fromJson(h.cast<String, Object?>()),
        ],
        complete: removes,
      );
      changed = true;
    }

    // The times, last and only with all of it here: a reading another own
    // device made counts here as made, and is not made again yet.
    if (whole) {
      for (final k in stamps) {
        final at = DateTime.tryParse('${stamped[k] ?? ''}');
        if (at == null) continue;
        final mineAt = DateTime.tryParse(db.meta(k) ?? '');
        if (mineAt == null || at.isAfter(mineAt)) {
          db.setMeta(k, at.toIso8601String());
        }
      }
    }
    if (changed) {
      PortalSync.started?.portfolioVersion.value++;
      PortalSync.started?.noticesVersion.value++;
      PortalSync.started?.notifyListeners();
    }
    return changed;
  }

  /// Asks for the [wanted] cases' records, each given to [take] as it comes;
  /// how many did not come.
  ///
  /// Packed, as many as go together, in as many pieces as they need: a
  /// case's list can be megabytes, a message one. A device whose Folio is
  /// from before that gives them as they are, a few to a message; one it
  /// cannot give so is left, never those behind it.
  Future<int> _askRecords(
    Future<Map<String, Object?>?> Function(Map<String, Object?>) asked,
    List<String> wanted,
    Future<String> Function(Map<String, Object?>) take,
  ) async {
    var left = wanted, lost = 0;
    var packs = true, tried = false;
    while (packs && left.isNotEmpty) {
      final batch = left.take(_packRecords).toList();
      final first = await asked({'parca': 'kayit-paket', 'anahtarlar': batch});
      if (first != null && first['paket'] is! String) {
        packs = false;
        break;
      }
      final pack = first == null ? null : await _wholePack(asked, first);
      // What came, and what is no longer there: neither is asked again.
      final done = <String>{};
      if (pack != null) {
        for (final json in pack) {
          done.add(await take(json));
        }
        for (final k in jsonList(first!['yok'])) {
          if (batch.contains('$k') && done.add('$k')) lost++;
        }
        PortalSync.started?.portfolioVersion.value++;
      }
      final rest = [
        for (final k in left)
          if (!done.contains(k)) k,
      ];
      if (rest.length == left.length) {
        // Once more, for a line dropped between two words.
        if (tried) return lost + left.length;
        tried = true;
        continue;
      }
      tried = false;
      left = rest;
    }

    var fails = 0, step = _recordsAtOnce;
    while (left.isNotEmpty) {
      final batch = left.take(step).toList();
      final answer = await asked({'parca': 'kayitlar', 'anahtarlar': batch});
      final came = <String>{
        for (final r in jsonList(answer?['kayitlar']))
          if (r is Map) await take(r.cast<String, Object?>()),
      };
      final rest = [
        for (final k in left)
          if (!came.contains(k)) k,
      ];
      if (rest.length < left.length) {
        fails = 0;
        step = _recordsAtOnce;
        left = rest;
      } else if (batch.length > 1) {
        step = 1;
      } else {
        lost++;
        left = left.sublist(1);
        if (++fails == _failsAtMost) return lost + left.length;
      }
    }
    return lost;
  }

  /// The records of the pack whose [first] piece came, the others asked for
  /// one by one; null when one did not come or they do not make a pack.
  static Future<List<Map<String, Object?>>?> _wholePack(
    Future<Map<String, Object?>?> Function(Map<String, Object?>) asked,
    Map<String, Object?> first,
  ) async {
    final id = first['kimlik'], total = first['toplam'];
    if (total is! int || total < 1 || total > 4096) return null;
    final text = StringBuffer(first['paket'] as String);
    for (var i = 1; i < total; i++) {
      final next = await asked({
        'parca': 'kayit-paket',
        'kimlik': id,
        'sira': i,
      });
      if (next == null || next['kimlik'] != id || next['paket'] is! String) {
        return null;
      }
      text.write(next['paket'] as String);
    }
    final packed = '$text';
    try {
      // Megabytes once unpacked: apart, for the window not to stand still.
      return await Isolate.run(() {
        final list = jsonDecode(utf8.decode(gzip.decode(base64Decode(packed))));
        return [
          for (final r in list as List) (r as Map).cast<String, Object?>(),
        ];
      });
    } catch (_) {
      return null;
    }
  }

  /// When the web last read every section of a case done, by [sections]:
  /// the earliest of them; null while one is missing or failed last.
  static DateTime? _webReadWhole(List<SectionState> sections) {
    final web = {
      for (final s in sections)
        if (s.channel == PortalChannel.uyapWeb) s.section: s,
    };
    DateTime? at;
    for (final section in CaseSection.values) {
      final s = web[section];
      final done = s?.succeeded;
      if (s == null || done == null || !s.result.done) return null;
      if (at == null || done.isBefore(at)) at = done;
    }
    return at;
  }

  /// What another own device asked for: a part of what is kept here.
  Future<Map<String, Object?>> answer(Map<String, Object?> asked) async {
    final db = await database();
    final keys = [
      for (final k in (asked['anahtarlar'] as List?) ?? const []) '$k',
    ];
    switch (asked['parca']) {
      case 'davalar':
        return {'davalar': db.casesOf(keys.take(_casesAtOnce))};
      case 'kayit-paket':
        return asked['sira'] is int
            ? _pieceOf('${asked['kimlik']}', asked['sira'] as int)
            : await _pack(keys);
      case 'kayitlar':
        // As many as fit in a message of a megabyte, sealed and in base64
        // (OfficeLink): the first always, the asker asks again for the rest.
        final out = <Map<String, Object?>>[];
        var size = 0;
        for (final k in keys.take(_recordsAtOnce)) {
          final r = await _shared(db, k);
          if (r == null) continue;
          final bytes = utf8.encode(jsonEncode(r)).length;
          if (out.isNotEmpty && size + bytes > _recordBytes) break;
          out.add(r);
          size += bytes;
        }
        return {'kayitlar': out};
      case 'bildirimler':
        return {
          'bildirimler': [
            for (final r in db.uyapNoticesOf(keys.take(_noticesAtOnce)))
              noticeToJson(r),
          ],
        };
      case 'durusmalar':
        return {'durusmalar': _hearings(db)};
      case 'durusmalarUzak':
        return {'durusmalarUzak': _hearings(db, far: true)};
    }
    return const {};
  }

  /// The kept record of [key] as another own device is given it, with what
  /// each channel read of it here, said: not told from its data.
  Future<Map<String, Object?>?> _shared(PortalDatabase db, String key) async {
    final shared = await store.recordToShare(key);
    if (shared == null) return null;
    return {
      ...shared,
      'bolumler': db.sectionsToShare(
        caseKey('${shared['esas'] ?? ''}', '${shared['mahkeme'] ?? ''}'),
      ),
    };
  }

  /// The packs being given, by their names: a piece is asked for after the
  /// one before it came. The last few, for as many devices asking at once.
  final _packs = <String, List<String>>{};
  static var _packed = 0;

  /// The first records of [keys] that go together, packed: its first piece,
  /// how many there are, and which of [keys] are not kept here (`yok`).
  Future<Map<String, Object?>> _pack(List<String> keys) async {
    final db = await database();
    final records = <String>[], none = <String>[];
    var size = 0;
    for (final k in keys.take(_packRecords)) {
      if (size > _packBytes) break;
      final r = await _shared(db, k);
      if (r == null) {
        none.add(k);
        continue;
      }
      final json = jsonEncode(r);
      records.add(json);
      size += json.length;
    }
    final text = await Isolate.run(
      () => base64Encode(gzip.encode(utf8.encode('[${records.join(',')}]'))),
    );
    final pieces = [
      for (var i = 0; i < text.length; i += _pieceLength)
        text.substring(i, _end(i, _pieceLength, text.length)),
    ];
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_packed++}';
    if (pieces.length > 1) {
      _packs[id] = pieces;
      while (_packs.length > 4) {
        _packs.remove(_packs.keys.first);
      }
    }
    return {
      'kimlik': id,
      'toplam': pieces.length,
      'paket': pieces.first,
      if (none.isNotEmpty) 'yok': none,
    };
  }

  /// Piece [i] of the pack [id]; the pack let go with its last.
  Map<String, Object?> _pieceOf(String id, int i) {
    final pieces = _packs[id];
    if (pieces == null || i < 1 || i >= pieces.length) return const {};
    if (i == pieces.length - 1) _packs.remove(id);
    return {'kimlik': id, 'paket': pieces[i]};
  }

  /// When each kept case was last read here: its record's reading, or
  /// a section read since (the record unchanged by it), whichever is later.
  /// So a section read on one device goes to the other though the case's
  /// record did not change.
  Future<Map<String, ({DateTime at, String sections, int length})>>
  _fetched() async {
    try {
      final db = await database();
      return {
        for (final (record, _) in await store.cases(counted: false))
          if (db.sectionsToShare(caseKey(record.number, record.court))
              case final shared)
            record.key: (
              at: _readAt(record.fetchedAt, shared)!,
              sections: _sectionsDigest(shared),
              // How long its list is: its documents and what hangs on them.
              length: record.documents.fold<int>(
                record.documents.length,
                (n, d) => n + d.attachments.length,
              ),
            ),
      };
    } catch (_) {
      return const {};
    }
  }

  /// The latest of [fetched] and the successes of the sections [shared]
  /// (as [PortalDatabase.sectionsToShare] gives them).
  static DateTime? _readAt(DateTime? fetched, Object? shared) {
    var at = fetched;
    for (final s in shared is List ? shared : const []) {
      if (s is! Map) continue;
      final done = DateTime.tryParse('${s['basari'] ?? ''}');
      if (done != null && (at == null || done.isAfter(at))) at = done;
    }
    return at;
  }

  /// The sections read done, as a short digest: alike on two devices
  /// when they have read the same sections at the same times.
  static String _sectionsDigest(List<Map<String, Object?>> shared) {
    final lines = [
      for (final s in shared)
        '${s['bolum']}|${s['kanal']}|${s['basari']}|${s['kismi']}',
    ]..sort();
    return PortalDatabase.digestOf(lines.join(';'));
  }

  static int _end(int i, int step, int length) =>
      i + step > length ? length : i + step;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static Map<String, Object?> noticeToJson(UyapNoticeRow r) => {
    'kaynak': r.source.name,
    'id': r.id,
    'mesaj': r.messageId,
    'baslik': r.title,
    'metin': r.body,
    'gonderildi': r.sentAt?.toIso8601String(),
    'uyapOkundu': r.remoteRead,
    'okundu': r.localRead,
    'okunduAn': r.localReadAt,
  };

  static UyapNoticeRow? noticeFromJson(Map<String, Object?> j) {
    final source = UyapNoticeSource.values
        .where((s) => s.name == j['kaynak'])
        .firstOrNull;
    final id = j['id'];
    if (source == null || id is! String || id.isEmpty) return null;
    return UyapNoticeRow(
      source: source,
      id: id,
      messageId: '${j['mesaj'] ?? ''}',
      title: '${j['baslik'] ?? ''}',
      body: '${j['metin'] ?? ''}',
      sentAt: DateTime.tryParse('${j['gonderildi'] ?? ''}'),
      remoteRead: j['uyapOkundu'] is bool ? j['uyapOkundu'] as bool : null,
      localRead: j['okundu'] is bool ? j['okundu'] as bool : null,
      localReadAt: j['okunduAn'] is String ? j['okunduAn'] as String : null,
    );
  }
}
