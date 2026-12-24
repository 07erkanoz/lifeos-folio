import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../platform/app_directories.dart';
import '../platform/machine_identity.dart';
import 'case_sections.dart';
import 'portal_case.dart';
import 'portal_channel.dart';
import 'portal_deadline.dart';
import '../uets/deadline_choice.dart';
import '../uets/notice_documents.dart';
import '../uets/notice_matcher.dart';
import '../uets/uets_api.dart';
import 'portal_hearing.dart';
import 'uyap_notice.dart';
import '../legal/deadlines/aidiyet.dart' show vekilOlarakGeciyor;
import '../uyap/uyap_web_service.dart' show UyapParty, UyapWebService;
import '../clients/client.dart';
import '../clients/client_accounts.dart' show Movement, MovementKind;
import '../enforcement/ledger_book.dart';
import '../notes/secret_notes.dart';
import '../sync/field_versions.dart';
import '../sync/hlc.dart';
import '../sync/sync_generation.dart';
import '../sync/sync_migration.dart';
import '../../models/json_shape.dart';

part 'portal_ai.dart';
part 'portal_agenda_versions.dart';
part 'portal_clients.dart';
part 'portal_notes.dart';
part 'portal_proposals.dart';
part 'portal_shared_ledger.dart';

/// A UETS notification as kept, with the case it is tied to.
class KeptNotice {
  final UetsMessage message;
  final String? caseKey;

  /// "auto" or "manual"; null while untied.
  final String? link;

  /// Whether the lawyer has looked at it in Folio. UETS's own read time is
  /// the day it was served and only opening it at UETS sets it; this is
  /// Folio's alone, for what the badges count, and never sent anywhere.
  final bool seen;
  const KeptNotice(this.message, {this.caseKey, this.link, this.seen = false});

  /// Not yet looked at: neither opened at UETS nor in Folio.
  bool get unread => message.read == null && !seen;
}

/// A note, a task or a deadline in the agenda: the lawyer's own, kept apart
/// from what the portals report so that no sync ever touches it.
class AgendaItem {
  final String id;

  /// "note", "task" or "deadline".
  final String kind;
  final String title;
  final String body;

  /// Local time; null for a note without a date.
  final DateTime? at;
  final bool allDay;
  final bool done;

  /// The case and hearing it belongs to, by key, if any.
  final String? caseKey;
  final String? hearingKey;
  final DateTime updated;

  /// A secret note (docs/senkron-plan.md R7): kept on the lawyer's own
  /// devices, never in the office's tasks, a shared case, the calendar
  /// written out or a document. For a notice's deadline, its body alone.
  final bool secret;

  /// The row as it was read, that this one was changed from ([copyWith]):
  /// what the lawyer changed is told apart from what came from another
  /// device since (docs/senkron-plan.md R1). Never kept.
  final AgendaItem? base;

  const AgendaItem({
    required this.id,
    required this.kind,
    required this.title,
    this.body = '',
    this.at,
    this.allDay = false,
    this.done = false,
    this.caseKey,
    this.hearingKey,
    required this.updated,
    this.secret = false,
    this.base,
  });

  static String newId() {
    final r = Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  AgendaItem copyWith({
    String? title,
    String? body,
    DateTime? at,
    bool? done,
    bool? secret,
    DateTime? updated,
  }) => AgendaItem(
    id: id,
    kind: kind,
    title: title ?? this.title,
    body: body ?? this.body,
    at: at ?? this.at,
    allDay: allDay,
    done: done ?? this.done,
    secret: secret ?? this.secret,
    caseKey: caseKey,
    hearingKey: hearingKey,
    updated: updated ?? DateTime.now(),
    base: base ?? this,
  );
}

/// What Folio knows of a case beyond the portals' answers (see
/// [PortalDatabase.caseStates]).
class CaseState {
  const CaseState({
    this.firstSeen,
    this.seenAt,
    this.fresh = 0,
    this.change,
    this.changeAt,
  });

  /// When the portfolio first brought it; null for one there from the start.
  final DateTime? firstSeen;

  /// When the lawyer last opened it.
  final DateTime? seenAt;

  /// Its documents not yet looked at.
  final int fresh;

  /// "3 yeni evrak", "Taraflar değişti" and the like, and when.
  final String? change;
  final DateTime? changeAt;

  /// New to the portfolio and not yet opened.
  bool get isNew =>
      firstSeen != null && (seenAt == null || seenAt!.isBefore(firstSeen!));
}

/// What Folio keeps of the portals on this computer: the merged cases and
/// hearings, and the agenda's own notes and tasks (UYGULAMAPLANI §4, §9).
/// One SQLite file in Folio's data folder; every write is one transaction.
class PortalDatabase {
  PortalDatabase._(this._db) {
    _db.execute('''
      PRAGMA journal_mode=WAL;
      PRAGMA busy_timeout=5000;
      CREATE TABLE IF NOT EXISTS cases (
        key TEXT PRIMARY KEY, json TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS hearings (
        key TEXT PRIMARY KEY, case_key TEXT NOT NULL, at TEXT NOT NULL,
        json TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS hearings_at ON hearings(at);
      CREATE INDEX IF NOT EXISTS hearings_case ON hearings(case_key);
      CREATE TABLE IF NOT EXISTS agenda (
        id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL,
        body TEXT NOT NULL DEFAULT '', at TEXT, all_day INTEGER NOT NULL DEFAULT 0,
        done INTEGER NOT NULL DEFAULT 0, case_key TEXT, hearing_key TEXT,
        updated TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS agenda_at ON agenda(at);
      CREATE TABLE IF NOT EXISTS uets (
        id TEXT PRIMARY KEY, sent TEXT, json TEXT NOT NULL,
        case_key TEXT, link TEXT);
      CREATE INDEX IF NOT EXISTS uets_sent ON uets(sent);
      CREATE TABLE IF NOT EXISTS uets_seen (
        id TEXT PRIMARY KEY, at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS case_state (
        key TEXT PRIMARY KEY, first_seen TEXT NOT NULL DEFAULT '',
        seen_at TEXT, fresh INTEGER NOT NULL DEFAULT 0, change TEXT,
        change_at TEXT);
      CREATE TABLE IF NOT EXISTS cases_revision (n INTEGER NOT NULL);
      INSERT INTO cases_revision SELECT 0
        WHERE NOT EXISTS (SELECT 1 FROM cases_revision);
      CREATE TRIGGER IF NOT EXISTS cases_written AFTER INSERT ON cases
        BEGIN UPDATE cases_revision SET n = n + 1; END;
      CREATE TRIGGER IF NOT EXISTS cases_removed AFTER DELETE ON cases
        BEGIN UPDATE cases_revision SET n = n + 1; END;
      CREATE TABLE IF NOT EXISTS uets_part (
        notice_id TEXT NOT NULL, part_id TEXT NOT NULL, name TEXT NOT NULL,
        mime TEXT NOT NULL DEFAULT '', seq INTEGER NOT NULL,
        PRIMARY KEY(notice_id, part_id));
      CREATE TABLE IF NOT EXISTS uets_manifest (
        notice_id TEXT PRIMARY KEY, state TEXT NOT NULL, fetched_at TEXT,
        error TEXT);
      CREATE TABLE IF NOT EXISTS uets_envelope (
        notice_id TEXT PRIMARY KEY, state TEXT NOT NULL, folder TEXT,
        package_path TEXT, envelope_path TEXT, envelope_text TEXT,
        attachments TEXT NOT NULL DEFAULT '[]', fetched_at TEXT, error TEXT);
      CREATE TABLE IF NOT EXISTS uets_document (
        notice_id TEXT NOT NULL, seq INTEGER NOT NULL, name TEXT NOT NULL,
        path TEXT NOT NULL, part_id TEXT, digest TEXT NOT NULL,
        state TEXT NOT NULL, text TEXT NOT NULL DEFAULT '', note TEXT,
        reader INTEGER NOT NULL, read_at TEXT NOT NULL,
        PRIMARY KEY(notice_id, seq));
      CREATE TABLE IF NOT EXISTS case_party (
        case_key TEXT NOT NULL, seq INTEGER NOT NULL, ad TEXT NOT NULL,
        rol TEXT NOT NULL, vekil TEXT NOT NULL DEFAULT '',
        tur TEXT NOT NULL DEFAULT '', kaynak TEXT NOT NULL,
        alindi TEXT NOT NULL, PRIMARY KEY(case_key, seq));
      CREATE INDEX IF NOT EXISTS case_party_ad ON case_party(ad);
      CREATE TABLE IF NOT EXISTS case_representation (
        case_key TEXT PRIMARY KEY, json TEXT NOT NULL, updated TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS deadline_choice (
        id TEXT PRIMARY KEY, notice_id TEXT NOT NULL, json TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS deadline_choice_notice
        ON deadline_choice(notice_id);
      CREATE TABLE IF NOT EXISTS deadline (
        id TEXT PRIMARY KEY, notice_id TEXT NOT NULL, case_key TEXT,
        rule_id TEXT NOT NULL, title TEXT NOT NULL, law TEXT NOT NULL,
        start_event TEXT NOT NULL, start_day TEXT, raw_day TEXT, due_day TEXT,
        state TEXT NOT NULL, ownership TEXT NOT NULL, reasons TEXT NOT NULL,
        evidence TEXT NOT NULL, engine INTEGER NOT NULL,
        calendar INTEGER NOT NULL, inputs TEXT NOT NULL,
        updated TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS deadline_notice ON deadline(notice_id);
      CREATE TABLE IF NOT EXISTS deadline_user (
        deadline_id TEXT PRIMARY KEY, done INTEGER NOT NULL DEFAULT 0,
        manual_day TEXT, title_override TEXT, body_override TEXT,
        confirmed_inputs TEXT, confirmed_at TEXT,
        dismissed INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE IF NOT EXISTS deadline_history (
        seq INTEGER PRIMARY KEY AUTOINCREMENT, deadline_id TEXT NOT NULL,
        at TEXT NOT NULL, inputs TEXT NOT NULL, engine INTEGER NOT NULL,
        calendar INTEGER NOT NULL, state TEXT NOT NULL, due_day TEXT,
        change TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS deadline_history_id
        ON deadline_history(deadline_id);
      CREATE TABLE IF NOT EXISTS deadline_legacy (
        legacy_id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL,
        body TEXT NOT NULL, at TEXT, all_day INTEGER NOT NULL,
        done INTEGER NOT NULL, case_key TEXT, hearing_key TEXT,
        updated TEXT NOT NULL, migrated_at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS deadline_map (
        legacy_id TEXT NOT NULL, deadline_id TEXT NOT NULL,
        PRIMARY KEY(legacy_id, deadline_id));
      CREATE TABLE IF NOT EXISTS uyap_notice (
        source TEXT NOT NULL, id TEXT NOT NULL,
        message_id TEXT NOT NULL DEFAULT '', title TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL DEFAULT '', sent TEXT, remote_read INTEGER,
        local_read INTEGER, first_seen TEXT NOT NULL, updated TEXT NOT NULL,
        PRIMARY KEY(source, id));
      CREATE INDEX IF NOT EXISTS uyap_notice_sent ON uyap_notice(sent);
      CREATE TABLE IF NOT EXISTS agenda_removed (
        id TEXT PRIMARY KEY, at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS case_section (
        case_key TEXT NOT NULL, bolum TEXT NOT NULL, kanal TEXT NOT NULL,
        sonuc TEXT NOT NULL, kismi INTEGER NOT NULL DEFAULT 0,
        basari TEXT, deneme TEXT NOT NULL,
        deneme_sayisi INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(case_key, bolum, kanal));
    ''');
    _db.execute(PortalClients._tables);
    _db.execute(PortalNotes._tables);
    _db.execute(PortalProposals._tables);
    _db.execute(PortalSharedLedger._tables);
    _db.execute(PortalAi._tables);
    // When the lawyer last decided on a deadline: for the newer to win
    // between their own devices.
    final columns = {
      for (final r in _db.select('PRAGMA table_info(deadline_user)'))
        r['name'] as String,
    };
    if (!columns.contains('updated')) {
      _db.execute('ALTER TABLE deadline_user ADD COLUMN updated TEXT');
    }
    // The day a deadline had when confirmed, for every device (B22).
    if (!columns.contains('confirmed_day')) {
      _db.execute('ALTER TABLE deadline_user ADD COLUMN confirmed_day TEXT');
    }
    // Each group's version (docs/senkron-plan.md R1, R5), and whether a
    // note is secret (R7).
    for (final (table, column, type) in const [
      ('agenda', 'surumler', 'TEXT'),
      ('agenda_removed', 'surum', 'TEXT'),
      ('agenda_removed', 'satir', 'TEXT'),
      ('deadline_user', 'surumler', 'TEXT'),
      ('case_representation', 'surum', 'TEXT'),
      ('task_note_clean', 'surum', 'TEXT'),
      ('agenda', 'gizli_not', 'INTEGER NOT NULL DEFAULT 0'),
      ('deadline_user', 'govde_gizli', 'INTEGER NOT NULL DEFAULT 0'),
      // When the lawyer said a notification read or unread: the later word
      // stands on their other devices, not whichever device asked last.
      ('uyap_notice', 'okundu_an', 'TEXT'),
      // When a hearing was first listed here: what took a moved one's place
      // is told from one that was there all along. Null from before.
      ('hearings', 'ilk', 'TEXT'),
    ]) {
      final has = _db
          .select('PRAGMA table_info($table)')
          .any((r) => r['name'] == column);
      if (!has) _db.execute('ALTER TABLE $table ADD COLUMN $column $type');
    }
    _fillConfirmedDays();
  }

  /// Told after the lawyer changed the agenda here, for their other
  /// devices to hear of it; not after what came from those.
  static void Function()? changed;

  /// Whether this device's person sees the clients' money, and who they
  /// are in the office (OwnSync tells): their own devices bring the money
  /// others wrote only while they may.
  static bool Function()? clientMoneyAllowed;
  static String Function()? clientPerson;

  /// The clients' records taken off here since last asked (unshared, the
  /// money no longer let), for their files to go too.
  final removedClientRecords = <ClientRecord>[];

  final Database _db;

  static PortalDatabase memory() => PortalDatabase._(sqlite3.openInMemory());
  static PortalDatabase open(String path) =>
      PortalDatabase._(sqlite3.open(path));

  static PortalDatabase? _shared;
  static Future<PortalDatabase>? _opening;

  /// The one in Folio's data folder, opened once however many ask at once.
  /// It is given only once the sync's schema is current and this opening
  /// counted (docs/senkron-plan.md R0, R2); either failing, it is closed
  /// and the failure told, nothing written.
  static Future<PortalDatabase> shared() {
    final shared = _shared;
    if (shared != null) return Future.value(shared);
    return _opening ??= _openShared().then(
      (db) => _shared = db,
      onError: (Object e, StackTrace st) {
        _opening = null;
        Error.throwWithStackTrace(e, st);
      },
    );
  }

  static Future<PortalDatabase> _openShared() async {
    final dir = Directory(
      p.join((await folioSupportDirectory()).path, 'portal'),
    );
    await dir.create(recursive: true);
    final db = open(p.join(dir.path, 'portal.sqlite'));
    try {
      SyncMigration.run(db, backups: Directory(p.join(dir.path, 'yedek')));
      await SyncGeneration.count(
        db,
        File(
          p.join((await folioSupportDirectory()).path, 'senkron-nesil.json'),
        ),
      );
      // Carried to another computer: an id of its own there.
      SyncClock.adoptMachine(db, MachineIdentity.current());
    } catch (_) {
      db.dispose();
      rethrow;
    }
    return db;
  }

  void dispose() => _db.dispose();

  /// A copy of the whole database at [path], made while it is open.
  void backupTo(String path) => _db.execute('VACUUM INTO ?', [path]);

  /// [action] in one transaction: all of it or none.
  void inTransaction(void Function() action) => _transaction(action);

  void _transaction(void Function() action) {
    // Within one already: part of it.
    if (_depth > 0) {
      action();
      return;
    }
    _db.execute('BEGIN IMMEDIATE');
    _depth++;
    try {
      action();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      _changedLater = false;
      rethrow;
    } finally {
      _depth--;
    }
    // What changed is told once it is written, not before.
    if (_depth == 0 && _changedLater) {
      _changedLater = false;
      PortalDatabase.changed?.call();
    }
  }

  int _depth = 0;
  bool _changedLater = false;

  /// [changed] told now, or after the transaction under way is written.
  void _notifyChanged() {
    if (_depth > 0) {
      _changedLater = true;
    } else {
      PortalDatabase.changed?.call();
    }
  }

  // Cases

  Map<String, PortalCase> cases() => {
    for (final row in _db.select('SELECT key, json FROM cases'))
      row['key'] as String: _case(row['json'] as String),
  };

  /// Counted up at every case written or removed, by any connection: what
  /// was made of the cases stands while it stays the same.
  int get casesRevision =>
      _db.select('SELECT n FROM cases_revision').first.columnAt(0) as int;

  /// One case as kept; null when it is not. Not all of them read for one.
  PortalCase? caseOf(String key) {
    final rows = _db.select('SELECT json FROM cases WHERE key=?', [key]);
    return rows.isEmpty ? null : _case(rows.first['json'] as String);
  }

  PortalCase _case(String json) => PortalCaseJson.fromJson(
    Map<String, Object?>.from(jsonDecode(json) as Map),
  );

  /// Merges [incoming] into what is kept, in one transaction: neither
  /// portal's fields overwrite the other's, and a case the answer leaves out
  /// stays. A case is written only when something in it changed; the same
  /// answer again writes nothing. Answers the keys of cases not kept
  /// before; those the portfolio brings are marked new unless [baseline]
  /// (the first reading of the portfolio, where nothing is news).
  ///
  /// [changed], when given, is told the key of every case written: new or
  /// changed, so that only those are asked about afterwards.
  Set<String> mergeCases(
    Iterable<PortalCase> incoming, {
    bool portfolio = false,
    bool baseline = false,
    Set<String>? changed,
  }) {
    final added = <String>{};
    _transaction(() {
      // The person's own portfolio naming a case makes it theirs: one once
      // shared with them and no longer (SharedCases) is no longer marked so.
      final owned = portfolio
          ? _db.prepare('DELETE FROM meta WHERE key=?')
          : null;
      final read = _db.prepare('SELECT json FROM cases WHERE key=?');
      final write = _db.prepare(
        'INSERT OR REPLACE INTO cases(key, json) VALUES(?, ?)',
      );
      final state = _db.prepare(
        'INSERT OR IGNORE INTO case_state(key, first_seen) VALUES(?, ?)',
      );
      final now = DateTime.now().toUtc().toIso8601String();
      try {
        for (final one in incoming) {
          owned?.execute([revokedShareKey(one.key)]);
          final rows = read.select([one.key]);
          final before = rows.isEmpty ? null : rows.first['json'] as String;
          final merged = before == null ? one : _case(before).merge(one);
          final json = jsonEncode(merged.toJson());
          if (json == before) continue;
          write.execute([merged.key, json]);
          // Only the portals' ids differ: they change with every session,
          // and kept as a hint they make nothing of the case new. Counted as
          // changed, every case was each time the portfolio was read, and
          // sent again to every own device.
          if (before != null && withoutIds(json) == withoutIds(before)) {
            continue;
          }
          changed?.add(merged.key);
          if (before == null) {
            added.add(merged.key);
            state.execute([merged.key, portfolio && !baseline ? now : '']);
          }
        }
      } finally {
        owned?.dispose();
        read.dispose();
        write.dispose();
        state.dispose();
      }
    });
    return added;
  }

  /// The meta key marking a case shared with this person and then no
  /// longer: kept here, but someone else's (SharedCases.revoked).
  static String revokedShareKey(String caseKey) =>
      'paylasim-kaldirilan|$caseKey';

  /// Who stopped sharing [caseKey] with this person, when someone did: the
  /// case is kept as an archive, its documents here readable, UYAP asked
  /// nothing of it. Null for any other case, and for one still arriving.
  ({String name})? revokedShare(String caseKey) =>
      _revokedFrom(meta(revokedShareKey(caseKey)));

  /// The keys of every case kept as such an archive, read at once.
  Set<String> revokedShares() => {
    for (final r in _db.select(
      "SELECT key, value FROM meta WHERE key LIKE 'paylasim-kaldirilan|%'",
    ))
      if (_revokedFrom(r['value'] as String?) != null)
        (r['key'] as String).substring('paylasim-kaldirilan|'.length),
  };

  static ({String name})? _revokedFrom(String? raw) {
    // Empty: not revoked. "*": a share still being kept (SharedCases).
    if (raw == null || raw.isEmpty || raw == '*') return null;
    try {
      final j = jsonDecode(raw);
      if (j is Map) return (name: '${j['ad'] ?? ''}');
    } catch (_) {
      /* Kept before the name was: who it was is not known. */
    }
    return (name: '');
  }

  // What Folio remembers beside the portals' answers.

  // What one of the person's own devices is given of UYAP's (Senkron's
  // "UYAP verileri", lib/services/sync/uyap_own_sync.dart).

  /// Each case kept, by key, with a short digest of what is kept of it:
  /// what another own device compares, before it asks for any.
  /// The portals' ids left out, which are this device's session's alone.
  Map<String, String> caseDigests() => {
    for (final r in _db.select('SELECT key, json FROM cases'))
      r['key'] as String: _digest(withoutIds(r['json'] as String)),
  };

  /// A kept case's JSON with its portals' ids emptied: they last a session
  /// and are no part of what is known of the case.
  static String withoutIds(String json) =>
      json.replaceFirst(_idsField, '"ids":{}');
  static final _idsField = RegExp(r'"ids":\{[^{}]*\}');

  /// The kept cases of [keys], as they are kept.
  List<Map<String, Object?>> casesOf(Iterable<String> keys) => [
    for (final key in keys)
      for (final r in _db.select('SELECT json FROM cases WHERE key=?', [key]))
        Map<String, Object?>.from(jsonDecode(r['json'] as String) as Map),
  ];

  /// Cases another own device kept, taken in field by field as a portal's
  /// answer is: the newer of each wins, nothing is marked new.
  ///
  /// Without the other device's ids: they are its session's, and taken in
  /// they would stand over this one's own.
  int adoptCases(Iterable<Map<String, Object?>> cases) {
    final changed = <String>{};
    mergeCases([
      for (final c in cases)
        if (PortalCaseJson.fromJson(c) case final got)
          PortalCase(
            key: got.key,
            number: got.number,
            court: got.court,
            family: got.family,
            status: got.status,
            parties: got.parties,
            details: got.details,
            documents: got.documents,
          ),
    ], changed: changed);
    return changed.length;
  }

  /// The notifications kept, each as "source|id" with whether the lawyer
  /// read it in Folio.
  Map<String, bool?> uyapNoticeKeys() => {
    for (final r in _db.select(
      'SELECT source, id, local_read FROM uyap_notice',
    ))
      '${r['source']}|${r['id']}': r['local_read'] == null
          ? null
          : r['local_read'] == 1,
  };

  /// The notifications of [keys] ("source|id"), with their bodies.
  List<UyapNoticeRow> uyapNoticesOf(Iterable<String> keys) => [
    for (final key in keys)
      if (key.split('|') case [final source, ...final rest])
        for (final r in _db.select(
          'SELECT * FROM uyap_notice WHERE source=? AND id=?',
          [source, rest.join('|')],
        ))
          _noticeRow(r),
  ];

  /// Notifications another own device kept: the new ones added with their
  /// bodies, and the lawyer's read or unread taken where it said one.
  int adoptUyapNotices(Iterable<UyapNoticeRow> rows) {
    final list = rows.toList();
    final added = saveUyapNotices(list);
    for (final r in list) {
      if (r.body.isNotEmpty && r.source == UyapNoticeSource.mobile) {
        setUyapNoticeBody(r.id, r.body);
      }
      final read = r.localRead;
      if (read == null) continue;
      final mine = _db.select(
        'SELECT local_read, okundu_an FROM uyap_notice WHERE source=? AND id=?',
        [r.source.name, r.id],
      ).firstOrNull;
      final mineAt = mine?['okundu_an'] as String?;
      final theirAt = r.localReadAt;
      // The later word: one with no time (an older Folio's) only where
      // this one's has none either.
      final take = theirAt == null
          ? mineAt == null
          : mineAt == null || theirAt.compareTo(mineAt) > 0;
      if (take) setUyapNoticeRead([r], read, at: theirAt);
    }
    return added.length;
  }

  static String _digest(String text) {
    // FNV-1a, 64 bits: enough to tell two kept forms apart.
    var h = 0xcbf29ce484222325;
    for (final c in utf8.encode(text)) {
      h ^= c;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toRadixString(16);
  }

  /// A short digest of [text], as [caseDigests] makes.
  static String digestOf(String text) => _digest(text);

  String? meta(String key) {
    final rows = _db.select('SELECT value FROM meta WHERE key=?', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  void setMeta(String key, String value) => _db.execute(
    'INSERT OR REPLACE INTO meta(key, value) VALUES(?, ?)',
    [key, value],
  );

  /// Each case's news: whether it came new to the portfolio, how many of
  /// its documents are new, and the last change seen in it.
  Map<String, CaseState> caseStates() => {
    for (final row in _db.select(
      'SELECT key, first_seen, seen_at, fresh, change, change_at '
      'FROM case_state',
    ))
      row['key'] as String: CaseState(
        firstSeen: DateTime.tryParse('${row['first_seen'] ?? ''}'),
        seenAt: DateTime.tryParse('${row['seen_at'] ?? ''}'),
        fresh: row['fresh'] as int? ?? 0,
        change: row['change'] as String?,
        changeAt: DateTime.tryParse('${row['change_at'] ?? ''}'),
      ),
  };

  /// A change found in [key]: [fresh] new documents, and what changed.
  void noteChange(String key, {required int fresh, String? change}) {
    _db.execute(
      'INSERT OR IGNORE INTO case_state(key, first_seen) VALUES(?, ?)',
      [key, ''],
    );
    _db.execute(
      'UPDATE case_state SET fresh=?, '
      'change=COALESCE(?, change), '
      'change_at=CASE WHEN ? IS NULL THEN change_at ELSE ? END WHERE key=?',
      [fresh, change, change, DateTime.now().toUtc().toIso8601String(), key],
    );
  }

  /// The lawyer opened [key]: it is no longer new, nor are its documents.
  void markSeen(String key) {
    _db.execute(
      'INSERT OR IGNORE INTO case_state(key, first_seen) VALUES(?, ?)',
      [key, ''],
    );
    _db.execute('UPDATE case_state SET seen_at=?, fresh=0 WHERE key=?', [
      DateTime.now().toUtc().toIso8601String(),
      key,
    ]);
  }

  // UYAP's notifications

  /// [rows] of one channel kept, in one transaction: each channel writes
  /// only its own rows, so UYAP Mobil's reading and the portal's never
  /// write over each other. What a row had is not lost to an answer
  /// without it (UYAP Mobil's list has no body); the lawyer's own read or
  /// unread is never touched. The rows new to Folio, for the desktop's
  /// word of them.
  bool hasUyapNotice(UyapNoticeRow r) => _db.select(
    'SELECT 1 FROM uyap_notice WHERE source=? AND id=?',
    [r.source.name, r.id],
  ).isNotEmpty;

  List<UyapNoticeRow> saveUyapNotices(
    Iterable<UyapNoticeRow> rows, {
    DateTime? now,
  }) {
    final at = (now ?? DateTime.now()).toIso8601String();
    final added = <UyapNoticeRow>[];
    _transaction(() {
      for (final r in rows) {
        final kept = _db.select(
          'SELECT 1 FROM uyap_notice WHERE source=? AND id=?',
          [r.source.name, r.id],
        );
        if (kept.isEmpty) {
          _db.execute(
            'INSERT INTO uyap_notice(source, id, message_id, title, body, '
            'sent, remote_read, first_seen, updated) '
            'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [
              r.source.name,
              r.id,
              r.messageId,
              r.title,
              r.body,
              r.sentAt?.toIso8601String(),
              r.remoteRead == null ? null : (r.remoteRead! ? 1 : 0),
              at,
              at,
            ],
          );
          added.add(r);
          continue;
        }
        _db.execute(
          'UPDATE uyap_notice SET '
          "message_id=CASE WHEN ?1<>'' THEN ?1 ELSE message_id END, "
          "title=CASE WHEN ?2<>'' THEN ?2 ELSE title END, "
          "body=CASE WHEN ?3<>'' THEN ?3 ELSE body END, "
          'sent=COALESCE(?4, sent), '
          'remote_read=COALESCE(?5, remote_read), updated=?6 '
          'WHERE source=?7 AND id=?8',
          [
            r.messageId,
            r.title,
            r.body,
            r.sentAt?.toIso8601String(),
            r.remoteRead == null ? null : (r.remoteRead! ? 1 : 0),
            at,
            r.source.name,
            r.id,
          ],
        );
      }
    });
    return added;
  }

  /// The body UYAP Mobil gave for one of its notifications.
  void setUyapNoticeBody(String id, String body) => _db.execute(
    "UPDATE uyap_notice SET body=? WHERE source='mobile' AND id=? "
    "AND body=''",
    [body, id],
  );

  /// UYAP Mobil's notifications with no body yet, newest first.
  List<UyapNoticeRow> uyapNoticesWithoutBody({
    int limit = 25,
    Set<String> skip = const {},
  }) => [
    for (final row in _db.select(
      "SELECT * FROM uyap_notice WHERE source='mobile' AND body='' "
      "AND message_id<>'' ORDER BY sent DESC LIMIT ?",
      [limit + skip.length],
    ))
      if (!skip.contains(row['id'])) _noticeRow(row),
  ].take(limit).toList();

  /// Every channel's rows since [since] (all when null), newest first.
  List<UyapNoticeRow> uyapNoticeRows({DateTime? since}) => [
    for (final row
        in since == null
            ? _db.select('SELECT * FROM uyap_notice ORDER BY sent DESC')
            : _db.select(
                'SELECT * FROM uyap_notice WHERE sent IS NULL OR sent>=? '
                'ORDER BY sent DESC',
                [since.toIso8601String()],
              ))
      _noticeRow(row),
  ];

  /// The lawyer's read or unread, on every row of a notification: both
  /// channels' rows of one say the same. [at]: when it was said, another
  /// device's time for its word; now for this one's.
  void setUyapNoticeRead(
    Iterable<UyapNoticeRow> rows,
    bool read, {
    String? at,
  }) {
    final when = at ?? DateTime.now().toUtc().toIso8601String();
    _transaction(() {
      for (final r in rows) {
        _db.execute(
          'UPDATE uyap_notice SET local_read=?, okundu_an=? '
          'WHERE source=? AND id=?',
          [read ? 1 : 0, when, r.source.name, r.id],
        );
      }
    });
  }

  UyapNoticeRow _noticeRow(Row row) {
    bool? flag(Object? v) => v == null ? null : v == 1;
    return UyapNoticeRow(
      source: UyapNoticeSource.values.byName(row['source'] as String),
      id: row['id'] as String,
      messageId: row['message_id'] as String,
      title: row['title'] as String,
      body: row['body'] as String,
      sentAt: row['sent'] == null
          ? null
          : DateTime.tryParse(row['sent'] as String),
      remoteRead: flag(row['remote_read']),
      localRead: flag(row['local_read']),
      localReadAt: row['okundu_an'] as String?,
    );
  }

  /// The notifications as the lawyer sees them, both channels' as one,
  /// each tied to its case in the portfolio where its body names it.
  List<UyapNotice> uyapNotices({DateTime? since, String? caseKey}) {
    final keys = {
      for (final row in _db.select('SELECT key FROM cases'))
        row['key'] as String,
    };
    final all = mergeUyapNotices(uyapNoticeRows(since: since), caseKeys: keys);
    return caseKey == null
        ? all
        : [
            for (final n in all)
              if (n.caseKey == caseKey) n,
          ];
  }

  // Hearings

  List<PortalHearing> hearings({
    DateTime? from,
    DateTime? to,
    String? caseKey,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (from != null) {
      where.add('at >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('at < ?');
      args.add(to.toIso8601String());
    }
    if (caseKey != null) {
      where.add('case_key = ?');
      args.add(caseKey);
    }
    final sql =
        'SELECT json FROM hearings'
        '${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'} ORDER BY at';
    return [
      for (final row in _db.select(sql, args))
        PortalHearing.fromJson(
          Map<String, Object?>.from(jsonDecode(row['json'] as String) as Map),
        ),
    ];
  }

  /// The hearings and inspections the notices' papers set, for [cases]:
  /// those the papers set before and no longer are taken off, but a day
  /// a portal listed too; [found] kept where no portal lists that minute.
  void replacePaperHearings(Set<String> cases, List<PortalHearing> found) =>
      _transaction(() {
        final keep = {for (final h in found) h.key};
        for (final key in cases) {
          for (final r in _db.select(
            'SELECT key, json FROM hearings WHERE case_key=?',
            [key],
          )) {
            final h = PortalHearing.fromJson(
              Map<String, Object?>.from(jsonDecode(r['json'] as String) as Map),
            );
            final paperOnly =
                h.ids.keys.every((c) => c == PortalChannel.uets) &&
                h.ids.isNotEmpty;
            if (paperOnly && !keep.contains(h.key)) {
              _db.execute('DELETE FROM hearings WHERE key=?', [h.key]);
            }
          }
        }
        for (final h in found) {
          final there = _db.select('SELECT 1 FROM hearings WHERE key=?', [
            h.key,
          ]);
          if (there.isNotEmpty) continue;
          _db.execute(
            'INSERT INTO hearings(key, case_key, at, json, ilk) '
            'VALUES(?,?,?,?,?)',
            [
              h.key,
              h.caseKey,
              h.at.toIso8601String(),
              jsonEncode(h.toJson()),
              DateTime.now().toIso8601String(),
            ],
          );
        }
      });

  /// The confirmed day of a confirmation made before it was kept, or come
  /// from a device that did not send it: read from this one's history.
  void _fillConfirmedDays() => _db.execute('''
    UPDATE deadline_user SET confirmed_day = (
      SELECT h.due_day FROM deadline_history h
      WHERE h.deadline_id = deadline_user.deadline_id
        AND h.inputs = deadline_user.confirmed_inputs
      ORDER BY h.seq DESC LIMIT 1)
    WHERE confirmed_day IS NULL AND confirmed_inputs IS NOT NULL
  ''');

  /// Merges one channel's answer for the window [from]–[to] (UYGULAMAPLANI
  /// §9.7). Only the web's [complete] answer, without errors and not empty,
  /// removes a hearing in the window it no longer lists: a moved hearing is
  /// a new one, and the old one would otherwise stay forever. The mobile
  /// API's answer never removes anything; a gap in a window is not a
  /// cancellation. Nor is a hearing of a case in [unread], whose row came
  /// but could not be read.
  void mergeHearings(
    PortalChannel channel,
    DateTime from,
    DateTime to,
    List<PortalHearing> incoming, {
    required bool complete,
    Set<String> unread = const {},
    DateTime? now,
  }) => _transaction(() {
    final first = (now ?? DateTime.now()).toIso8601String();
    final read = _db.prepare('SELECT json, ilk FROM hearings WHERE key=?');
    final write = _db.prepare(
      'INSERT OR REPLACE INTO hearings(key, case_key, at, json, ilk) '
      'VALUES(?,?,?,?,?)',
    );
    try {
      for (final one in incoming) {
        final rows = read.select([one.key]);
        final merged = rows.isEmpty
            ? one
            : PortalHearing.fromJson(
                Map<String, Object?>.from(
                  jsonDecode(rows.first['json'] as String) as Map,
                ),
              ).merge(one);
        write.execute([
          merged.key,
          merged.caseKey,
          merged.at.toIso8601String(),
          jsonEncode(merged.toJson()),
          rows.isEmpty ? first : rows.first['ilk'],
        ]);
      }
    } finally {
      read.dispose();
      write.dispose();
    }
    if (channel == PortalChannel.uyapWeb && complete && incoming.isNotEmpty) {
      final keep = {for (final h in incoming) h.key};
      final gone = <PortalHearing>[];
      for (final old in hearings(from: from, to: to)) {
        // A day only a notice's papers set (an inspection) is not UYAP's
        // to take off (refreshNoticeEvents keeps those).
        final paperOnly =
            old.ids.isNotEmpty &&
            old.ids.keys.every((c) => c == PortalChannel.uets);
        if (!keep.contains(old.key) &&
            !paperOnly &&
            !unread.contains(old.number)) {
          _db.execute('DELETE FROM hearings WHERE key=?', [old.key]);
          gone.add(old);
        }
      }
      _noteGone(gone);
    }
  });

  /// When each coming hearing of [caseKey] was first listed here, by its
  /// key; without those kept from before it was noted.
  Map<String, DateTime> hearingsListedAt(String caseKey) => {
    for (final r in _db.select(
      'SELECT key, ilk FROM hearings WHERE case_key=? AND ilk IS NOT NULL',
      [caseKey],
    ))
      r['key'] as String: ?DateTime.tryParse('${r['ilk']}'),
  };

  static const _goneKey = 'durusma_kalkan';

  /// Keeps which coming hearings UYAP stopped listing, to be said: their
  /// day was changed, most often.
  void _noteGone(List<PortalHearing> gone) {
    final now = DateTime.now();
    final came = [
      for (final h in gone)
        if (h.at.isAfter(now)) (caseKey: h.caseKey, at: h.at, noted: now),
    ];
    if (came.isEmpty) return;
    final all = [...came, ...goneHearings()].take(60);
    setMeta(
      _goneKey,
      jsonEncode([
        for (final g in all)
          {
            'dosya': g.caseKey,
            'gun': g.at.toIso8601String(),
            'goruldu': g.noted.toIso8601String(),
          },
      ]),
    );
  }

  /// The coming hearings UYAP's list no longer names, the last noticed
  /// first: which case's, what day it was, and when it was noticed.
  List<({String caseKey, DateTime at, DateTime noted})> goneHearings() {
    final raw = meta(_goneKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [
        for (final g in jsonDecode(raw) as List)
          (
            caseKey: '${(g as Map)['dosya']}',
            at: DateTime.parse('${g['gun']}'),
            noted: DateTime.parse('${g['goruldu']}'),
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  // UETS

  /// The notifications kept, newest first, each with the case it was tied
  /// to (UYGULAMAPLANI §9.8) and how.
  List<KeptNotice> notices({String? caseKey}) => [
    for (final r
        in caseKey == null
            ? _db.select(
                'SELECT json, case_key, link, s.id IS NOT NULL AS seen '
                'FROM uets LEFT JOIN uets_seen s USING(id) ORDER BY sent DESC',
              )
            : _db.select(
                'SELECT json, case_key, link, s.id IS NOT NULL AS seen '
                'FROM uets LEFT JOIN uets_seen s USING(id) WHERE case_key=? '
                'ORDER BY sent DESC',
                [caseKey],
              ))
      KeptNotice(
        UetsMessage.fromJson(
          Map<String, Object?>.from(jsonDecode(r['json'] as String) as Map),
        ),
        caseKey: r['case_key'] as String?,
        link: r['link'] as String?,
        seen: r['seen'] == 1,
      ),
  ];

  /// Marks notifications [ids] as looked at in Folio. UETS is not told,
  /// and its read time, the day of service, stays as UETS gave it.
  void markNoticesSeen(Iterable<String> ids) => _transaction(() {
    final write = _db.prepare(
      'INSERT OR IGNORE INTO uets_seen(id, at) VALUES(?, ?)',
    );
    final now = DateTime.now().toIso8601String();
    try {
      for (final id in ids) {
        if (id.isNotEmpty) write.execute([id, now]);
      }
    } finally {
      write.dispose();
    }
  });

  /// The notifications' ids, newest first; nothing else read.
  List<String> noticeIds() => [
    for (final r in _db.select('SELECT id FROM uets ORDER BY sent DESC'))
      r['id'] as String,
  ];

  /// The subjects of the notifications [ids], by id.
  Map<String, String> noticeSubjects(Set<String> ids) {
    if (ids.isEmpty) return const {};
    final out = <String, String>{};
    final read = _db.prepare('SELECT json FROM uets WHERE id=?');
    try {
      for (final id in ids) {
        final rows = read.select([id]);
        if (rows.isEmpty) continue;
        final json = jsonDecode(rows.first['json'] as String);
        if (json is Map) out[id] = '${json['subject'] ?? ''}';
      }
    } finally {
      read.dispose();
    }
    return out;
  }

  /// One notification as kept; null when it is not.
  KeptNotice? notice(String id) {
    final rows = _db.select(
      'SELECT json, case_key, link, s.id IS NOT NULL AS seen '
      'FROM uets LEFT JOIN uets_seen s USING(id) WHERE uets.id=?',
      [id],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return KeptNotice(
      UetsMessage.fromJson(
        Map<String, Object?>.from(jsonDecode(r['json'] as String) as Map),
      ),
      caseKey: r['case_key'] as String?,
      link: r['link'] as String?,
      seen: r['seen'] == 1,
    );
  }

  /// Keeps [messages] as UETS gave them; the tie to a case stays.
  void mergeNotices(Iterable<UetsMessage> messages) => _transaction(() {
    final write = _db.prepare('''
      INSERT INTO uets(id, sent, json) VALUES(?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET sent=excluded.sent, json=excluded.json''');
    try {
      for (final m in messages) {
        if (m.id.isEmpty) continue;
        write.execute([
          m.id,
          m.sent?.toIso8601String(),
          jsonEncode(m.toJson()),
        ]);
      }
    } finally {
      write.dispose();
    }
  });

  /// Ties notification [id] to [caseKey]; [link] says how: "auto" for the
  /// matcher's single candidate, "manual" for the lawyer's choice, which
  /// the matcher never undoes.
  void linkNotice(String id, String? caseKey, String? link) => _db.execute(
    'UPDATE uets SET case_key=?, link=? WHERE id=?',
    [caseKey, link, id],
  );

  // Agenda

  /// Changes since it was opened, made here or by another connection (a
  /// worker's): what was read of it stands while this stays the same.
  (int, int) get revision => (
    _db.select('PRAGMA data_version').first.columnAt(0) as int,
    _db.select('SELECT total_changes()').first.columnAt(0) as int,
  );

  /// The agenda: the lawyer's own notes, tasks and deadlines, and the
  /// notices' deadlines the lawyer confirmed or gave a day (see
  /// [KeptDeadline.onAgenda]). The old rows the notices' deadlines were
  /// kept in before are not shown: they live on as [deadlines] records.
  List<AgendaItem> agenda({DateTime? from, DateTime? to, String? caseKey}) {
    final where = <String>[
      if (from != null && to != null) 'at >= ? AND at < ?',
      if (caseKey != null) 'case_key = ?',
    ];
    final rows = _db.select(
      'SELECT * FROM agenda'
      '${where.isEmpty ? '' : ' WHERE ${where.join(' AND ')}'} ORDER BY at',
      [
        if (from != null && to != null) ...[
          from.toIso8601String(),
          to.toIso8601String(),
        ],
        ?caseKey,
      ],
    );
    final all = [
      for (final d in deadlines(decidedOnly: true))
        if (caseKey == null || d.record.caseKey == caseKey) d,
    ];
    final byId = {for (final d in all) d.record.id: d};
    // An old row stays until the lawyer has decided on every deadline it
    // was carried over to, or had marked it done; marked as the old
    // reckoning it is.
    final carried = <String, List<String>>{};
    for (final r in _db.select(
      'SELECT legacy_id, deadline_id FROM deadline_map',
    )) {
      (carried[r['legacy_id'] as String] ??= []).add(
        r['deadline_id'] as String,
      );
    }
    final legacy = {
      for (final r in _db.select('SELECT legacy_id FROM deadline_legacy'))
        r['legacy_id'] as String,
    };
    final own = [
      for (final i in _agendaRows(rows))
        if (!legacy.contains(i.id))
          i
        else if (!i.done &&
            // One never touched by the lawyer is not among those read.
            (carried[i.id] ?? const []).any(
              (id) => !(byId[id]?.decided ?? false),
            ))
          i.copyWith(
            body: [
              if (i.body.isNotEmpty) i.body,
              'önceki hesap · İncelenecek sürelerden kontrol edin',
            ].join(' · '),
            updated: i.updated,
          ),
    ];
    final subjects = noticeSubjects({
      for (final d in all)
        if (d.onAgenda) d.record.noticeId,
    });
    final kept =
        [
          for (final d in all)
            if (d.onAgenda) _agendaOf(d, subjects[d.record.noticeId]),
        ].where(
          (i) =>
              from == null ||
              to == null ||
              (i.at != null && !i.at!.isBefore(from) && i.at!.isBefore(to)),
        );
    if (kept.isEmpty) return own;
    final shown = [...own, ...kept];
    shown.sort((a, b) {
      final x = a.at, y = b.at;
      if (x == null || y == null) return x == null ? (y == null ? 0 : -1) : 1;
      return x.compareTo(y);
    });
    return shown;
  }

  /// Every notice's list of documents at once (see [manifest]).
  Map<
    String,
    ({String state, String? fetchedAt, List<({String id, String name})> parts})
  >
  manifests() {
    final parts = <String, List<({String id, String name})>>{};
    for (final r in _db.select(
      'SELECT notice_id, part_id, name FROM uets_part ORDER BY notice_id, seq',
    )) {
      (parts[r['notice_id'] as String] ??= []).add((
        id: r['part_id'] as String,
        name: r['name'] as String,
      ));
    }
    return {
      for (final r in _db.select(
        'SELECT notice_id, state, fetched_at FROM uets_manifest',
      ))
        r['notice_id'] as String: (
          state: r['state'] as String,
          fetchedAt: r['fetched_at'] as String?,
          parts: parts[r['notice_id'] as String] ?? const [],
        ),
    };
  }

  /// [subject] is its notice's subject, for the court and number the
  /// deadline belongs to.
  AgendaItem _agendaOf(KeptDeadline d, [String? subject]) {
    final day = DateTime.parse(d.day!);
    final r = d.record;
    final parsed = subject == null ? null : NoticeSubject.parse(subject);
    return AgendaItem(
      id: r.id,
      kind: 'deadline',
      title: d.user?.titleOverride ?? r.title,
      body:
          d.user?.bodyOverride ??
          [
            if (r.law.isNotEmpty) r.law,
            parsed == null ? 'UETS' : '${parsed.unit} · ${parsed.number}',
          ].join(' · '),
      at: DateTime(day.year, day.month, day.day),
      allDay: true,
      done: d.user?.done ?? false,
      caseKey: r.caseKey,
      updated: r.updated,
      secret: d.user?.bodySecret ?? false,
    );
  }

  List<AgendaItem> _agendaRows(ResultSet rows) => [
    for (final r in rows)
      AgendaItem(
        id: r['id'] as String,
        kind: r['kind'] as String,
        title: r['title'] as String,
        body: r['body'] as String,
        at: r['at'] == null ? null : DateTime.parse(r['at'] as String),
        allDay: r['all_day'] == 1,
        done: r['done'] == 1,
        caseKey: r['case_key'] as String?,
        hearingKey: r['hearing_key'] as String?,
        updated: DateTime.parse(r['updated'] as String),
        secret: r['gizli_not'] == 1,
      ),
  ];

  /// Keeps [item]. A notice's deadline shown on the agenda is not an
  /// agenda row: what the lawyer changed on it (done, the day, the title)
  /// goes to the lawyer's decisions on that deadline.
  void saveAgenda(AgendaItem item) {
    final kept = deadline(item.id);
    if (kept != null) {
      final shown = kept.onAgenda ? _agendaOf(kept) : null;
      // What the lawyer changed of it as it was shown; what came from
      // another device since stays (R1).
      final from = item.base ?? shown;
      final user = kept.user ?? DeadlineUser(deadlineId: item.id);
      String? day(DateTime? d) => d == null ? null : _dayKey(d);
      saveDeadlineUser(
        user.copyWith(
          done: item.base == null || item.done != item.base!.done
              ? item.done
              : null,
          manualDay: from != null && day(item.at) != day(from.at)
              ? day(item.at)
              : null,
          titleOverride: from != null && item.title != from.title
              ? item.title
              : null,
          bodyOverride: from != null && item.body != from.body
              ? item.body
              : null,
          bodySecret: from == null || item.secret != from.secret
              ? item.secret
              : null,
        ),
      );
      return;
    }
    // An old row still shown: what the lawyer changed goes on it, not the
    // note the agenda shows it with.
    final legacy = _db.select(
      'SELECT body FROM agenda WHERE id=? AND id IN '
      '(SELECT legacy_id FROM deadline_legacy)',
      [item.id],
    );
    if (legacy.isNotEmpty) {
      final body = legacy.first['body'] as String;
      // Done or not done on the old row is the lawyer's word on the one
      // deadline it was carried over to; with several, it stays the row's.
      final to = [
        for (final r in _db.select(
          'SELECT deadline_id FROM deadline_map WHERE legacy_id=?',
          [item.id],
        ))
          r['deadline_id'] as String,
      ];
      if (to.length == 1) {
        final d = deadline(to.single);
        if (d != null) {
          saveDeadlineUser(
            (d.user ?? DeadlineUser(deadlineId: to.single)).copyWith(
              done: item.done,
            ),
          );
        }
      }
      _saveAgendaRow(
        AgendaItem(
          id: item.id,
          kind: item.kind,
          title: item.title,
          body: item.body.contains('önceki hesap') ? body : item.body,
          at: item.at,
          allDay: item.allDay,
          done: item.done,
          caseKey: item.caseKey,
          hearingKey: item.hearingKey,
          updated: item.updated,
          secret: item.secret,
          base: item.base,
        ),
      );
      return;
    }
    // The row and the mark of it made secret, together (R7).
    var saved = false;
    _transaction(() => saved = _saveAgendaRow(item));
    if (saved) changed?.call();
  }

  /// False for a row taken off: a change made of it as it was shown does
  /// not bring it back ([restoreAgenda] does).
  bool _saveAgendaRow(AgendaItem item) => _agendaSave(item);

  /// Takes [id] off the agenda: a notice's deadline is only set aside by
  /// the lawyer, and still shown on its notice.
  void removeAgenda(String id) {
    final kept = deadline(id);
    if (kept != null) {
      saveDeadlineUser(
        (kept.user ?? DeadlineUser(deadlineId: id)).copyWith(dismissed: true),
      );
      return;
    }
    // Kept, so that it is not brought back from another device.
    _agendaRemove(id);
    changed?.call();
  }

  /// The agenda as the lawyer's other devices take it (docs/buro.md,
  /// Senkron): their own rows, those taken off, and their word on the
  /// notices' deadlines. Notices' old rows stay on each device.
  Map<String, Object?> agendaExport() {
    // A confirmation of before its day was kept goes with its day.
    _fillConfirmedDays();
    return _agendaExport();
  }

  Map<String, Object?> _agendaExport() => {
    'satirlar': [
      for (final r in _db.select(
        'SELECT * FROM agenda WHERE id NOT IN '
        '(SELECT legacy_id FROM deadline_legacy)',
      ))
        {for (final c in r.keys) c: r[c]},
    ],
    'silinen': {
      for (final r in _db.select('SELECT id, at FROM agenda_removed'))
        r['id'] as String: r['at'] as String,
    },
    // With what each said and its lifecycle version (R5).
    'silinenler': _agendaRemovedExport(),
    'kararlar': [
      for (final r in _db.select('SELECT * FROM deadline_user'))
        {for (final c in r.keys) c: r[c]},
    ],
    // The deadlines the lawyer chose, and whom they act for in a case.
    'secimler': [
      for (final r in _db.select(
        'SELECT id, notice_id, json FROM deadline_choice',
      ))
        {for (final c in r.keys) c: r[c]},
    ],
    'temsil': [
      for (final r in _db.select('SELECT * FROM case_representation'))
        {for (final c in r.keys) c: r[c]},
    ],
    // The clients' cards, minutes and powers of attorney.
    ...clientsExport(),
  };

  /// The notices whose deadlines the last [agendaMerge] gave other grounds
  /// to (a deadline chosen, whom the lawyer acts for), to be made again.
  Set<String> mergedNotices = const {};

  /// Why the last [agendaMerge] did not take all of it; null when it did.
  Object? mergeTrouble;

  /// Takes another device's [agendaExport]: of each row and decision, each
  /// group as the later of the two changed it; a row taken off or not by
  /// the later lifecycle version. True when anything here changed.
  bool agendaMerge(Object? theirs) {
    if (theirs is! Map) return false;
    var changedHere = false;
    mergeTrouble = null;
    _db.execute('BEGIN');
    try {
      // Group by group, each the later version's (R1); taken off or not
      // by the later lifecycle version (R5).
      if (_agendaMergeRows(theirs)) changedHere = true;
      if (_decisionMerge(theirs)) changedHere = true;
      final touched = <String>{};
      for (final r in (jsonList(theirs['secimler']))) {
        if (r is! Map || r['id'] is! String || r['notice_id'] is! String) {
          continue;
        }
        if (r['json'] is! String) continue;
        final had = _db.select('SELECT 1 FROM deadline_choice WHERE id=?', [
          r['id'],
        ]);
        if (had.isNotEmpty) continue;
        _db.execute(
          'INSERT INTO deadline_choice(id, notice_id, json) VALUES(?,?,?)',
          [r['id'], r['notice_id'], r['json']],
        );
        touched.add(r['notice_id'] as String);
        changedHere = true;
      }
      final represented = _representationMerge(theirs);
      if (represented.changed) changedHere = true;
      touched.addAll(represented.notices);
      mergedNotices = touched;
      _fillConfirmedDays();
      _db.execute('COMMIT');
    } catch (e) {
      _db.execute('ROLLBACK');
      mergeTrouble = e;
      return false;
    }
    // In a transaction of its own: what the agenda took stands if a client
    // does not.
    try {
      final allowed = clientMoneyAllowed?.call() ?? true;
      if (clientsMerge(theirs.cast<String, Object?>(), money: allowed)) {
        changedHere = true;
      }
      if (!allowed) {
        forgetClientMoney(keepPerson: clientPerson?.call() ?? '');
      }
    } catch (e) {
      mergeTrouble = e;
    }
    return changedHere;
  }

  static String _dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  // Notices' documents

  /// Keeps the list of [noticeId]'s documents as UETS gave it; [error]
  /// when it could not be had, so that "not asked yet", "asked, none" and
  /// "could not be had" stay apart.
  void saveManifest(
    String noticeId,
    List<({String id, String name, String mime})>? parts, {
    String? error,
    DateTime? now,
  }) => _transaction(() {
    final at = (now ?? DateTime.now()).toIso8601String();
    if (parts == null) {
      _db.execute(
        'INSERT OR REPLACE INTO uets_manifest(notice_id, state, fetched_at, '
        "error) VALUES(?, 'hata', ?, ?)",
        [noticeId, at, error ?? ''],
      );
      return;
    }
    _db.execute('DELETE FROM uets_part WHERE notice_id=?', [noticeId]);
    for (var i = 0; i < parts.length; i++) {
      _db.execute(
        'INSERT OR REPLACE INTO uets_part(notice_id, part_id, name, mime, seq) '
        'VALUES(?, ?, ?, ?, ?)',
        [noticeId, parts[i].id, parts[i].name, parts[i].mime, i],
      );
    }
    _db.execute(
      'INSERT OR REPLACE INTO uets_manifest(notice_id, state, fetched_at, '
      'error) VALUES(?, ?, ?, NULL)',
      [noticeId, parts.isEmpty ? 'bos' : 'alindi', at],
    );
  });

  /// [noticeId]'s documents as last kept: the state ('alinmadi' when never
  /// asked, 'alindi', 'bos' or 'hata'), when, and the documents in order.
  ({String state, String? fetchedAt, List<({String id, String name})> parts})
  manifest(String noticeId) {
    final m = _db.select(
      'SELECT state, fetched_at FROM uets_manifest WHERE notice_id=?',
      [noticeId],
    );
    if (m.isEmpty) return (state: 'alinmadi', fetchedAt: null, parts: const []);
    return (
      state: m.first['state'] as String,
      fetchedAt: m.first['fetched_at'] as String?,
      parts: [
        for (final r in _db.select(
          'SELECT part_id, name FROM uets_part WHERE notice_id=? ORDER BY seq',
          [noticeId],
        ))
          (id: r['part_id'] as String, name: r['name'] as String),
      ],
    );
  }

  // Notices' packages

  /// What a notice's package gave, as kept: 'indirildi' (the envelope read),
  /// 'zarfYok' (a package without an envelope), 'metinYok' (an envelope
  /// with no text layer) or 'hata'; and where its files are.
  void saveEnvelope(NoticeEnvelope e) => _db.execute(
    '''INSERT OR REPLACE INTO uets_envelope(notice_id, state, folder,
       package_path, envelope_path, envelope_text, attachments, fetched_at,
       error) VALUES(?,?,?,?,?,?,?,?,?)''',
    [
      e.noticeId,
      e.state,
      e.folder,
      e.packagePath,
      e.envelopePath,
      e.envelopeText,
      jsonEncode([
        for (final a in e.attachments) {'ad': a.name, 'yol': a.path},
      ]),
      e.fetchedAt?.toIso8601String(),
      e.error,
    ],
  );

  NoticeEnvelope? envelope(String noticeId) {
    final rows = _db.select('SELECT * FROM uets_envelope WHERE notice_id=?', [
      noticeId,
    ]);
    return rows.isEmpty ? null : _envelope(rows.first);
  }

  Map<String, NoticeEnvelope> envelopes() => {
    for (final r in _db.select('SELECT * FROM uets_envelope'))
      r['notice_id'] as String: _envelope(r),
  };

  NoticeEnvelope _envelope(Row r) => NoticeEnvelope(
    noticeId: r['notice_id'] as String,
    state: r['state'] as String,
    folder: r['folder'] as String?,
    packagePath: r['package_path'] as String?,
    envelopePath: r['envelope_path'] as String?,
    envelopeText: r['envelope_text'] as String?,
    attachments: [
      for (final a in jsonDecode(r['attachments'] as String) as List)
        if (a is Map) (name: '${a['ad']}', path: '${a['yol']}'),
    ],
    fetchedAt: r['fetched_at'] == null
        ? null
        : DateTime.parse(r['fetched_at'] as String),
    error: r['error'] as String?,
  );

  /// A notice's documents as read (see [readNoticeDocuments]), all of
  /// them at once in place of those read before.
  void saveNoticeDocuments(String noticeId, List<NoticeDocument> docs) {
    _db.execute('BEGIN');
    try {
      _db.execute('DELETE FROM uets_document WHERE notice_id=?', [noticeId]);
      for (final d in docs) {
        _db.execute(
          '''INSERT INTO uets_document(notice_id, seq, name, path, part_id,
             digest, state, text, note, reader, read_at)
             VALUES(?,?,?,?,?,?,?,?,?,?,?)''',
          [
            d.noticeId,
            d.seq,
            d.name,
            d.path,
            d.partId,
            d.digest,
            d.state,
            d.text,
            d.note,
            d.reader,
            d.readAt.toIso8601String(),
          ],
        );
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Where a case's parties may come from, the better last: a notice's
  /// package, the parties read on their own, UYAP Mobil, a case reading
  /// whose channel is not known (another device's, and those kept before
  /// the channels were told apart), the web portal, which owns them.
  static const partySources = [
    'paket',
    'taraflar',
    'uyap_mobil',
    'uyap',
    'uyap_web',
  ];

  /// A case's parties as UYAP gave them, one row each: name, role, its
  /// lawyers, person or institution, and where they came from (one of
  /// [partySources]). A source as good as the one kept, or better, gives
  /// the list, each party still keeping the counsel and kind the kept one
  /// knew; a worse case reading only adds the parties not kept and fills
  /// what the kept lack (UYAP Mobil never takes the web's counsel away); a
  /// notice's package or the parties read on their own change nothing a
  /// case reading gave. Names
  /// shortened ("A** E**") never take the place of names whole. Kept for
  /// whose a deadline is, and for the clients' own accounts.
  void saveCaseParties(
    String caseKey,
    List<UyapParty> parties, {
    required String source,
  }) {
    if (parties.isEmpty) return;
    int rank(Object? s) => partySources.indexOf('$s');
    final keptSource = _db.select(
      'SELECT kaynak FROM case_party WHERE case_key=? LIMIT 1',
      [caseKey],
    ).firstOrNull?['kaynak'];
    final kept = caseParties(caseKey: caseKey)[caseKey] ?? const [];
    final keptShort = kept.any((t) => isShortenedName(t.name));
    final comeShort = parties.any((t) => isShortenedName(t.name));
    final List<UyapParty> next;
    final String nextSource;
    final mobile = source == 'uyap_mobil';
    // A kept name shortened ("A** E**") takes a whole one it surely is:
    // the only one of its role with the same initials, keeping its counsel.
    List<UyapParty> named() => [
      for (final k in kept)
        if (isShortenedName(k.name))
          switch ([
            for (final t in parties)
              if (!isShortenedName(t.name) && _sameInitials(k, t)) t,
          ]) {
            [final only] => UyapParty(
              only.name,
              k.role.isNotEmpty ? k.role : only.role,
              k.lawyer.isNotEmpty ? k.lawyer : only.lawyer,
              k.kind.isNotEmpty ? k.kind : only.kind,
            ),
            _ => k,
          }
        else
          k,
    ];
    if (kept.isEmpty) {
      next = parties;
      nextSource = source;
    } else if (keptShort && !comeShort && !mobile) {
      // Whole names over shortened ones, from whatever source: those it
      // names whole, the shortened gone; the kept whole ones stay with what
      // they had.
      next = UyapParty.merge([
        for (final t in named())
          if (!isShortenedName(t.name)) t,
      ], parties);
      nextSource = rank(source) >= rank(keptSource) ? source : '$keptSource';
    } else if (!mobile &&
        rank(source) >= rank(keptSource) &&
        !(comeShort && !keptShort)) {
      // The web's (or a reading of no known channel) gives the list.
      next = UyapParty.fill(parties, kept);
      nextSource = source;
    } else if (rank(source) < rank('uyap_mobil')) {
      // A notice's package, the parties read on their own: a case read of
      // UYAP knows better.
      return;
    } else {
      // UYAP Mobil only adds and fills, never drops one kept; shortened
      // names it names whole are made whole.
      next = UyapParty.merge(named(), [
        for (final t in parties)
          if (!isShortenedName(t.name) || keptShort) t,
      ]);
      nextSource = rank(source) > rank(keptSource) ? source : '$keptSource';
    }
    // Nothing new: kept as they are, with the day they came.
    if (keptSource == nextSource &&
        kept.length == next.length &&
        [
          for (var i = 0; i < kept.length; i++)
            kept[i].identity == next[i].identity,
        ].every((x) => x)) {
      return;
    }
    final at = DateTime.now().toIso8601String();
    _db.execute('BEGIN');
    try {
      _db.execute('DELETE FROM case_party WHERE case_key=?', [caseKey]);
      for (var i = 0; i < next.length; i++) {
        final t = next[i];
        _db.execute(
          'INSERT INTO case_party(case_key, seq, ad, rol, vekil, tur, kaynak, '
          'alindi) VALUES(?,?,?,?,?,?,?,?)',
          [caseKey, i, t.name, t.role, t.lawyer, t.kind, nextSource, at],
        );
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// What [channel]'s reading of [caseKey] came to, section by section: a
  /// section read (or found empty, or not shown) is counted done, with the
  /// day; one that did not come keeps its last success and counts the
  /// tries. Each channel's apart: UYAP Mobil's parties are not the web's
  /// counsel.
  void saveSections(
    String caseKey,
    PortalChannel channel,
    Iterable<SectionOutcome> outcomes, {
    DateTime? at,
  }) {
    if (outcomes.isEmpty) return;
    final now = (at ?? DateTime.now()).toIso8601String();
    _db.execute('BEGIN');
    try {
      for (final o in outcomes) {
        final done = o.result.done;
        _db.execute(
          '''INSERT INTO case_section(case_key, bolum, kanal, sonuc, kismi,
               basari, deneme, deneme_sayisi) VALUES(?,?,?,?,?,?,?,?)
             ON CONFLICT(case_key, bolum, kanal) DO UPDATE SET
               sonuc=excluded.sonuc,
               kismi=CASE WHEN excluded.basari IS NULL
                 THEN case_section.kismi ELSE excluded.kismi END,
               basari=COALESCE(excluded.basari, case_section.basari),
               deneme=excluded.deneme,
               deneme_sayisi=CASE WHEN excluded.basari IS NULL
                 THEN case_section.deneme_sayisi + 1 ELSE 0 END''',
          [
            caseKey,
            o.section.name,
            channel.name,
            o.result.name,
            o.partial ? 1 : 0,
            done ? now : null,
            now,
            done ? 0 : 1,
          ],
        );
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// [caseKey]'s sections as each channel last read them.
  List<SectionState> sections(String caseKey) => [
    for (final r in _db.select('SELECT * FROM case_section WHERE case_key=?', [
      caseKey,
    ]))
      SectionState(
        section: CaseSection.values.byName(r['bolum'] as String),
        channel: PortalChannel.values.byName(r['kanal'] as String),
        result: SectionResult.values.byName(r['sonuc'] as String),
        partial: (r['kismi'] as int) == 1,
        succeeded: DateTime.tryParse('${r['basari'] ?? ''}'),
        tried: DateTime.parse(r['deneme'] as String),
        tries: r['deneme_sayisi'] as int,
      ),
  ];

  /// [caseKey]'s sections read done, for the person's other devices.
  List<Map<String, Object?>> sectionsToShare(String caseKey) => [
    for (final s in sections(caseKey))
      // Read done as it last was: one failed since is not said read.
      if (s.succeeded case final at? when s.result.done)
        {
          'bolum': s.section.name,
          'kanal': s.channel.name,
          'sonuc': s.result.name,
          'kismi': s.partial,
          'basari': at.toIso8601String(),
        },
  ];

  /// Sections another own device read done, taken where read later there
  /// than here; what does not parse is passed over. Only what was said is
  /// taken: nothing is told from the data a record holds.
  void adoptSections(String caseKey, Object? shared) {
    if (shared is! List) return;
    final mine = {
      for (final s in sections(caseKey)) (s.section, s.channel): s.succeeded,
    };
    for (final j in shared) {
      if (j is! Map) continue;
      final section = CaseSection.values.asNameMap()['${j['bolum']}'];
      final channel = PortalChannel.values.asNameMap()['${j['kanal']}'];
      final result = SectionResult.values.asNameMap()['${j['sonuc']}'];
      final at = DateTime.tryParse('${j['basari'] ?? ''}');
      if (section == null ||
          channel == null ||
          result == null ||
          !result.done ||
          at == null) {
        continue;
      }
      if (mine[(section, channel)] case final have? when !at.isAfter(have)) {
        continue;
      }
      _db.execute(
        '''INSERT INTO case_section(case_key, bolum, kanal, sonuc, kismi,
             basari, deneme, deneme_sayisi) VALUES(?,?,?,?,?,?,?,0)
           ON CONFLICT(case_key, bolum, kanal) DO UPDATE SET
             sonuc=excluded.sonuc, kismi=excluded.kismi,
             basari=excluded.basari, deneme=excluded.deneme,
             deneme_sayisi=0''',
        [
          caseKey,
          section.name,
          channel.name,
          result.name,
          j['kismi'] == true ? 1 : 0,
          at.toIso8601String(),
          at.toIso8601String(),
        ],
      );
    }
  }

  /// Every case's parties kept, by case key; of [caseKey] alone when given.
  Map<String, List<UyapParty>> caseParties({String? caseKey}) {
    final out = <String, List<UyapParty>>{};
    for (final r in _db.select(
      'SELECT * FROM case_party'
      '${caseKey == null ? '' : ' WHERE case_key=?'} ORDER BY case_key, seq',
      [?caseKey],
    )) {
      (out[r['case_key'] as String] ??= []).add(
        UyapParty(
          r['ad'] as String,
          r['rol'] as String,
          r['vekil'] as String,
          r['tur'] as String,
        ),
      );
    }
    return out;
  }

  /// The lawyer's clients in [caseKey]: the parties they said they act for,
  /// else those whose lawyers name [lawyer] in UYAP.
  List<({String ad, String rol})> clientsOf(String caseKey, {String? lawyer}) {
    final said = representation(caseKey);
    if (said.isNotEmpty) return said;
    return [
      for (final t in caseParties(caseKey: caseKey)[caseKey] ?? const [])
        if (vekilOlarakGeciyor(t.lawyer, lawyer)) (ad: t.name, rol: t.role),
    ];
  }

  /// [representation] of every case at once, by its key: the portfolio's
  /// thousands of rows read with one query, not one each.
  Map<String, List<({String ad, String rol})>> representations() => {
    for (final r in _db.select(
      'SELECT case_key, json FROM case_representation',
    ))
      r['case_key'] as String: [
        for (final t in jsonList(jsonDecode(r['json'] as String)))
          if (t is Map) (ad: '${t['ad']}', rol: '${t['rol']}'),
      ],
  };

  /// Whom the lawyer said they act for in the case [caseKey]: each party's
  /// name and role; empty while not said.
  List<({String ad, String rol})> representation(String caseKey) {
    final rows = _db.select(
      'SELECT json FROM case_representation WHERE case_key=?',
      [caseKey],
    );
    if (rows.isEmpty) return const [];
    return [
      for (final t in jsonDecode(rows.first['json'] as String) as List)
        if (t is Map) (ad: '${t['ad']}', rol: '${t['rol']}'),
    ];
  }

  /// [parties] the lawyer acts for in [caseKey]; none forgets it.
  void setRepresentation(
    String caseKey,
    List<({String ad, String rol})> parties,
  ) {
    // None said is kept too, as an empty word: the lawyer's other devices
    // would bring the old one back otherwise. What was kept is seen first,
    // so that this word comes after it (R2).
    final kept = _db.select(
      'SELECT updated, surum FROM case_representation WHERE case_key=?',
      [caseKey],
    );
    if (kept.isNotEmpty) {
      SyncClock.observe(
        this,
        Hlc.tryParse(kept.first['surum']) ??
            Hlc.fromLegacy(kept.first['updated']),
      );
    }
    _db.execute(
      'INSERT OR REPLACE INTO case_representation(case_key, json, updated, '
      'surum) VALUES(?,?,?,?)',
      [
        caseKey,
        jsonEncode([
          for (final t in parties) {'ad': t.ad, 'rol': t.rol},
        ]),
        DateTime.now().toIso8601String(),
        '${SyncClock.of(this).tick()}',
      ],
    );
  }

  /// A deadline the lawyer chose for a notice (see [DeadlineChoice]).
  void saveDeadlineChoice(DeadlineChoice c) => _db.execute(
    'INSERT OR REPLACE INTO deadline_choice(id, notice_id, json) '
    'VALUES(?,?,?)',
    [c.id, c.noticeId, jsonEncode(c.toJson())],
  );

  List<DeadlineChoice> deadlineChoices(String noticeId) => [
    for (final r in _db.select(
      'SELECT json FROM deadline_choice WHERE notice_id=? ORDER BY rowid',
      [noticeId],
    ))
      DeadlineChoice.fromJson(jsonDecode(r['json'] as String) as Map),
  ];

  List<NoticeDocument> noticeDocuments(String noticeId) => [
    for (final r in _db.select(
      'SELECT * FROM uets_document WHERE notice_id=? ORDER BY seq',
      [noticeId],
    ))
      _document(r),
  ];

  NoticeDocument _document(Row r) => NoticeDocument(
    noticeId: r['notice_id'] as String,
    seq: r['seq'] as int,
    name: r['name'] as String,
    path: r['path'] as String,
    partId: r['part_id'] as String?,
    digest: r['digest'] as String,
    state: r['state'] as String,
    text: r['text'] as String,
    note: r['note'] as String?,
    reader: r['reader'] as int,
    readAt: DateTime.parse(r['read_at'] as String),
  );

  // Notices' deadlines

  /// The notices' deadlines; of [noticeId] alone when given; with
  /// [decidedOnly], only those the lawyer did something with (confirmed,
  /// gave a day, marked, set aside), the only ones the agenda can show:
  /// the rest are not read at all.
  List<KeptDeadline> deadlines({
    String? noticeId,
    bool decidedOnly = false,
  }) => [
    for (final r
        in noticeId == null
            ? _db.select(
                'SELECT d.*, u.deadline_id AS u_id, u.done, u.manual_day, '
                'u.title_override, u.body_override, u.confirmed_inputs, '
                'u.confirmed_at, u.dismissed, u.confirmed_day AS u_day, u.govde_gizli, '
                '$_confirmedDay FROM deadline d '
                '${decidedOnly ? 'JOIN' : 'LEFT JOIN'} '
                'deadline_user u ON u.deadline_id = d.id ORDER BY d.due_day',
              )
            : _db.select(
                'SELECT d.*, u.deadline_id AS u_id, u.done, u.manual_day, '
                'u.title_override, u.body_override, u.confirmed_inputs, '
                'u.confirmed_at, u.dismissed, u.confirmed_day AS u_day, u.govde_gizli, '
                '$_confirmedDay FROM deadline d LEFT JOIN '
                'deadline_user u ON u.deadline_id = d.id WHERE d.notice_id=? '
                'ORDER BY d.due_day',
                [noticeId],
              ))
      _keptDeadline(r),
  ];

  KeptDeadline? deadline(String id) {
    final rows = _db.select(
      'SELECT d.*, u.deadline_id AS u_id, u.done, u.manual_day, '
      'u.title_override, u.body_override, u.confirmed_inputs, '
      'u.confirmed_at, u.dismissed, u.confirmed_day AS u_day, u.govde_gizli, '
      '$_confirmedDay FROM deadline d LEFT JOIN deadline_user u '
      'ON u.deadline_id = d.id WHERE d.id=?',
      [id],
    );
    return rows.isEmpty ? null : _keptDeadline(rows.first);
  }

  /// The day a deadline had when the lawyer confirmed it: its history's
  /// line of the inputs confirmed.
  static const _confirmedDay =
      '(SELECT h.due_day FROM deadline_history h WHERE h.deadline_id = d.id '
      'AND h.inputs = u.confirmed_inputs ORDER BY h.seq DESC LIMIT 1) '
      'AS confirmed_day';

  KeptDeadline _keptDeadline(Row r) {
    final record = DeadlineRecord(
      id: r['id'] as String,
      noticeId: r['notice_id'] as String,
      caseKey: r['case_key'] as String?,
      ruleId: r['rule_id'] as String,
      title: r['title'] as String,
      law: r['law'] as String,
      startEvent: r['start_event'] as String,
      startDay: r['start_day'] as String?,
      rawDay: r['raw_day'] as String?,
      dueDay: r['due_day'] as String?,
      state: r['state'] as String,
      ownership: r['ownership'] as String,
      reasons: [
        for (final x in jsonDecode(r['reasons'] as String) as List)
          DeadlineReason.fromJson(x),
      ],
      evidence: Map<String, Object?>.from(
        jsonDecode(r['evidence'] as String) as Map,
      ),
      engine: r['engine'] as int,
      calendar: r['calendar'] as int,
      inputs: r['inputs'] as String,
      updated: DateTime.parse(r['updated'] as String),
    );
    final user = r['u_id'] == null
        ? null
        : DeadlineUser(
            deadlineId: record.id,
            done: r['done'] == 1,
            manualDay: r['manual_day'] as String?,
            titleOverride: r['title_override'] as String?,
            bodyOverride: r['body_override'] as String?,
            confirmedInputs: r['confirmed_inputs'] as String?,
            confirmedAt: r['confirmed_at'] == null
                ? null
                : DateTime.parse(r['confirmed_at'] as String),
            dismissed: r['dismissed'] == 1,
            confirmedDay: r['u_day'] as String?,
            bodySecret: r['govde_gizli'] == 1,
          );
    return KeptDeadline(
      record,
      user,
      // Kept with the confirmation, else read from the history.
      confirmedDay: r['u_day'] as String? ?? r['confirmed_day'] as String?,
    );
  }

  /// [noticeId]'s deadlines as the engine now makes them, in one
  /// transaction: a record whose inputs and state are unchanged is not
  /// written; a changed one is, with a line in its history; one no longer
  /// made is kept as 'eski', never deleted. The lawyer's decisions are
  /// not touched here.
  void replaceNoticeDeadlines(
    String noticeId,
    List<DeadlineRecord> fresh, {
    DateTime? now,
  }) => _transaction(() {
    final at = (now ?? DateTime.now()).toIso8601String();
    final before = {
      for (final d in deadlines(noticeId: noticeId)) d.record.id: d.record,
    };
    for (final r in fresh) {
      final old = before.remove(r.id);
      if (old != null &&
          old.inputs == r.inputs &&
          old.state == r.state &&
          old.caseKey == r.caseKey &&
          old.reasonsJson == r.reasonsJson) {
        continue;
      }
      _writeDeadline(r);
      _history(r, at, old == null ? 'yeni' : 'yeniden hesaplandı');
    }
    for (final old in before.values) {
      if (old.state == 'eski') continue;
      final gone = old.withState(
        'eski',
        reasons: [
          const DeadlineReason(
            'artikUretilmiyor',
            'Bu süre artık hesaplanmıyor (tebligatın bilgisi ya da kural '
                'değişti).',
          ),
          ...old.reasons,
        ],
        updated: now,
      );
      _writeDeadline(gone);
      _history(gone, at, 'artık üretilmiyor');
    }
  });

  void _writeDeadline(DeadlineRecord r) => _db.execute(
    '''INSERT OR REPLACE INTO deadline(id, notice_id, case_key, rule_id, title,
       law, start_event, start_day, raw_day, due_day, state, ownership,
       reasons, evidence, engine, calendar, inputs, updated)
       VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
    [
      r.id,
      r.noticeId,
      r.caseKey,
      r.ruleId,
      r.title,
      r.law,
      r.startEvent,
      r.startDay,
      r.rawDay,
      r.dueDay,
      r.state,
      r.ownership,
      r.reasonsJson,
      r.evidenceJson,
      r.engine,
      r.calendar,
      r.inputs,
      r.updated.toIso8601String(),
    ],
  );

  void _history(DeadlineRecord r, String at, String change) => _db.execute(
    'INSERT INTO deadline_history(deadline_id, at, inputs, engine, calendar, '
    'state, due_day, change) VALUES(?,?,?,?,?,?,?,?)',
    [r.id, at, r.inputs, r.engine, r.calendar, r.state, r.dueDay, change],
  );

  /// [id]'s history, oldest first.
  List<({DateTime at, String state, String? dueDay, String change})>
  deadlineHistory(String id) => [
    for (final r in _db.select(
      'SELECT at, state, due_day, change FROM deadline_history '
      'WHERE deadline_id=? ORDER BY seq',
      [id],
    ))
      (
        at: DateTime.parse(r['at'] as String),
        state: r['state'] as String,
        dueDay: r['due_day'] as String?,
        change: r['change'] as String,
      ),
  ];

  void saveDeadlineUser(DeadlineUser u) {
    _decisionSave(u);
    changed?.call();
  }

  /// Confirms [id] on the inputs it has now; refused for one without a day.
  bool confirmDeadline(String id, {DateTime? now}) {
    final kept = deadline(id);
    if (kept == null ||
        kept.record.state != 'aday' ||
        kept.record.dueDay == null ||
        kept.record.startDay == null) {
      return false;
    }
    saveDeadlineUser(
      (kept.user ?? DeadlineUser(deadlineId: id)).copyWith(
        confirmedInputs: kept.record.inputs,
        confirmedAt: now ?? DateTime.now(),
        confirmedDay: kept.record.dueDay,
      ),
    );
    return true;
  }

  // The agenda rows the notices' deadlines were kept in before

  /// The notices' deadline rows of the agenda not yet carried over; of
  /// [noticeId] alone when given.
  List<AgendaItem> legacyNoticeDeadlines({String? noticeId}) => _agendaRows(
    _db.select(
      "SELECT * FROM agenda WHERE kind='deadline' AND id LIKE ? "
      'AND id NOT IN (SELECT legacy_id FROM deadline_legacy)',
      [noticeId == null ? 'uets:%' : 'uets:$noticeId:%'],
    ),
  );

  /// Keeps [old] as it was, tied to [to] (none, one or more records), and
  /// takes it off the agenda's own rows. Nothing of it is deleted.
  void archiveLegacy(AgendaItem old, List<String> to, {DateTime? now}) =>
      _transaction(() {
        _db.execute(
          '''INSERT OR IGNORE INTO deadline_legacy(legacy_id, kind, title, body,
             at, all_day, done, case_key, hearing_key, updated, migrated_at)
             VALUES(?,?,?,?,?,?,?,?,?,?,?)''',
          [
            old.id,
            old.kind,
            old.title,
            old.body,
            old.at?.toIso8601String(),
            old.allDay ? 1 : 0,
            old.done ? 1 : 0,
            old.caseKey,
            old.hearingKey,
            old.updated.toIso8601String(),
            (now ?? DateTime.now()).toIso8601String(),
          ],
        );
        for (final id in to) {
          _db.execute(
            'INSERT OR IGNORE INTO deadline_map(legacy_id, deadline_id) '
            'VALUES(?, ?)',
            [old.id, id],
          );
        }
      });

  /// The old row [deadlineId] was carried over from, if any.
  AgendaItem? legacyOf(String deadlineId) {
    final rows = _agendaRows(
      _db.select(
        'SELECT l.legacy_id AS id, l.kind, l.title, l.body, l.at, l.all_day, '
        'l.done, l.case_key, l.hearing_key, l.updated FROM deadline_legacy l '
        'JOIN deadline_map m ON m.legacy_id = l.legacy_id '
        'WHERE m.deadline_id=?',
        [deadlineId],
      ),
    );
    return rows.isEmpty ? null : rows.first;
  }
}

/// Whether [name] is a party's name UYAP shortened ("A** E**", "A.. E..",
/// "A. E."): known by its initials only, it names no client.
/// Whether the shortened [short] ("A** E**", "A. E.") is [whole] by its
/// initials and role.
bool _sameInitials(UyapParty short, UyapParty whole) {
  List<String> initials(String name) => [
    for (final w in UyapWebService.fold(name).trim().split(RegExp(r'\s+')))
      if (w.isNotEmpty) w.substring(0, 1),
  ];
  final a = initials(short.name), b = initials(whole.name);
  final ra = UyapWebService.fold(short.role).trim();
  final rb = UyapWebService.fold(whole.role).trim();
  return a.isNotEmpty &&
      a.length == b.length &&
      a.join() == b.join() &&
      (ra.isEmpty || rb.isEmpty || ra == rb);
}

bool isShortenedName(String name) {
  final t = name.trim();
  if (t.isEmpty) return false;
  if (t.contains('*')) return true;
  final words = t.split(RegExp(r'\s+'));
  return words.every(
    (w) => RegExp(r'^\p{L}{1,2}\.+$', unicode: true).hasMatch(w),
  );
}
