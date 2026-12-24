import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../clients/client.dart';
import '../clients/client_accounts.dart';
import '../clients/client_overview.dart';
import '../editor/lawyer_profile.dart';
import '../launcher/launcher_bridge.dart';
import '../office/office_network.dart';
import '../office/office_task.dart';
import '../platform/app_directories.dart';
import '../portal/portal_database.dart';
import '../portal/portal_hearing.dart';
import '../uyap/uyap_mobile_api.dart';
import '../uyap/uyap_web_service.dart';

/// Hat (com.erkan.hat.telefon, the lawyer's own dialer) and Folio
/// (docs/HAT-ENTEGRASYONU.md). When a client calls, Hat shows their cases,
/// hearings, things to do, deadlines, account and open notes; a note written
/// in the call comes back as a meeting record ("Telefon görüşmesi").
///
/// Hat reads nothing of the database: Folio writes what Hat may see to
/// `hat/ozet.json` in its own folder, and Android's `HatSaglayici` gives it
/// to Hat alone (its package and signature checked), Folio running or not.
/// Notes Hat sends wait in `hat/gelen/` until Folio keeps them ([apply]).
///
/// Never in it: a secret note (R7), a hidden note's text, a client whose card
/// says not in Hat ([Client.hatOff]), the account unless allowed.
class HatBridge {
  HatBridge._();

  static const _infoKey = 'hat_bilgi';
  static const _moneyKey = 'hat_para';
  static const _notesKey = 'hat_not';
  static const _appliedKey = 'hat_uygulanan';
  static const _hereKey = 'hat_kurulu';
  static const _lawyerKey = 'hat_avukat';
  static const _channel = MethodChannel('lifeos_evrak/documents');

  /// Hat is on this phone, signed as Hat (last asked): the settings, the
  /// card's switch and the file are there only then.
  static bool get here => present.value;
  static set here(bool on) => present.value = on;

  /// [here], for a page or a dialog open while Hat is removed.
  static final present = ValueNotifier<bool>(false);

  @visibleForTesting
  static bool? hereForTest;

  /// Asked of Android again; kept for the background task, which cannot ask.
  static Future<bool> lookHere(PortalDatabase? db) async {
    if (hereForTest case final given?) return here = given;
    if (!Platform.isAndroid) return here = false;
    try {
      here = await _channel.invokeMethod<bool>('hatKurulu') ?? false;
      db?.setMeta(_hereKey, here ? '1' : '0');
    } catch (_) {
      here = db?.meta(_hereKey) == '1';
    }
    return here;
  }

  /// "Hat'a müvekkil bilgisi ver": off unless turned on (KVKK, as LifeOS's
  /// agenda names).
  static bool gives(PortalDatabase db) => db.meta(_infoKey) == '1';

  /// "Para bilgisini de ver": off unless turned on.
  static bool givesMoney(PortalDatabase db) => db.meta(_moneyKey) == '1';

  /// "Hat'tan görüşme notu al": on unless turned off.
  static bool takesNotes(PortalDatabase db) => db.meta(_notesKey) != '0';

  static void setGives(PortalDatabase db, bool on) =>
      db.setMeta(_infoKey, on ? '1' : '0');
  static void setGivesMoney(PortalDatabase db, bool on) =>
      db.setMeta(_moneyKey, on ? '1' : '0');
  static void setTakesNotes(PortalDatabase db, bool on) =>
      db.setMeta(_notesKey, on ? '1' : '0');

  /// How far ahead the calendar goes.
  static const days = 120;

  /// The MID of a client with no card yet: this and its folded name. The
  /// card is made when Hat sends something for it ([cardFor]).
  static const unmatchedPrefix = 'ad:';

  /// A company, an office, the state: not a person's name, which Hat would
  /// match with a contact's first name and surname.
  static bool looksLikeBody(String name) => RegExp(
    r'((?:^|[\s,])A\.?\s?Ş(?:$|[\s,.])|LTD|ŞTİ|ŞİRKET|BANKA|BELEDİYE|KOOP|VAKF|VAKIF|DERNE|BAKANLI|'
    r'MÜDÜRLÜ|BAŞKANLI|HAZİNE|ÜNİVERSİTE|SANAYİ|TİCARET|HOLDİNG|SİGORTA|'
    r'KURUM|SENDİKA|ODASI|BİRLİĞİ|VALİLİ|KAYMAKAM)',
  ).hasMatch(name.replaceAll('i', 'İ').toUpperCase());

  /// The card [mid] names: a card kept, or for [unmatchedPrefix] the client
  /// only seen in the cases so far, its card made now (as the client page
  /// makes it). Null when there is no such client (any more).
  static Client? cardFor(
    PortalDatabase db,
    String mid, {
    required DateTime now,
    String? lawyer,
  }) {
    if (!mid.startsWith(unmatchedPrefix)) {
      final c = db.clientCard(mid);
      return c == null || c.removed ? null : c;
    }
    final folded = mid.substring(unmatchedPrefix.length);
    if (folded.isEmpty) return null;
    // Made since (another note, a number, the lawyer): that card.
    for (final c in db.clientCards()) {
      if (!c.removed && c.folded.contains(folded)) return c;
    }
    final entry = db
        .clientEntries(lawyer: lawyer)
        .where((e) => e.client == null && e.key == folded)
        .firstOrNull;
    if (entry == null) return null;
    final made = Client(
      id: Client.newId(),
      name: entry.name,
      updated: now,
      person: PortalDatabase.clientPerson?.call() ?? '',
    );
    db.saveClient(made);
    return made;
  }

  /// [number] put on [card]: its phone if blank, else its second if blank.
  /// The card as kept; null when it had the number already or has no room
  /// (two others: the lawyer's to choose, not Hat's).
  static Client? withNumber(Client card, String number) {
    final key = numberKey(number);
    if (key.length != 10) return null;
    if (numberKey(card.phone) == key || numberKey(card.phone2) == key) {
      return null;
    }
    if (card.phone.trim().isEmpty) return card.copyWith(phone: number.trim());
    if (card.phone2.trim().isEmpty) {
      return card.copyWith(phone2: number.trim());
    }
    return null;
  }

  /// [number] taken off [card] (its phone or second phone); null when it
  /// has not got it.
  static Client? withoutNumber(Client card, String number) {
    final key = numberKey(number);
    if (key.length != 10) return null;
    if (numberKey(card.phone) == key) return card.copyWith(phone: '');
    if (numberKey(card.phone2) == key) return card.copyWith(phone2: '');
    return null;
  }

  /// The numbers Hat matched with a contact (`hat/numara/<id>.json`: MID,
  /// NUMARA) put on the clients' cards. How many cards changed.
  static Future<int> applyNumbers(
    PortalDatabase db,
    Directory folder, {
    DateTime? now,
    String? lawyer,
  }) async {
    if (!await folder.exists()) return 0;
    final at = now ?? DateTime.now();
    var changed = 0;
    final files = [
      await for (final f in folder.list())
        if (f is File && f.path.endsWith('.json')) f,
    ];
    files.sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      Map<String, Object?> j;
      try {
        final v = jsonDecode(await f.readAsString());
        if (v is! Map) throw const FormatException();
        j = v.cast<String, Object?>();
      } catch (_) {
        if (at.difference(await f.lastModified()) > const Duration(days: 7)) {
          await _remove(f);
        }
        continue;
      }
      if (gives(db) && (j['SIL'] == 1 || j['SIL'] == true)) {
        // Hat's "Ayır": the number taken off the card it is on; no card is
        // made for it.
        final mid = '${j['MID'] ?? ''}';
        final card = mid.startsWith(unmatchedPrefix)
            ? null
            : db.clientCard(mid);
        final kept = card == null || card.removed
            ? null
            : withoutNumber(card, '${j['NUMARA'] ?? ''}');
        if (kept != null) {
          db.saveClient(kept);
          changed++;
        }
      } else if (gives(db)) {
        final card = cardFor(db, '${j['MID'] ?? ''}', now: at, lawyer: lawyer);
        final kept = card == null
            ? null
            : withNumber(card, '${j['NUMARA'] ?? ''}');
        if (kept != null) {
          db.saveClient(kept);
          changed++;
        }
      }
      await _remove(f);
    }
    return changed;
  }

  /// The last ten digits: 0532…, +90 532…, 532… are one number.
  static String numberKey(String number) {
    final d = number.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  static int _ms(DateTime? t) => t?.millisecondsSinceEpoch ?? 0;

  /// What Hat may see at [now]: the settings, and with [gives] every client
  /// who is not kept out of Hat, a phone or not: one with none (UYAP gives
  /// no phones) is for Hat to match with the phone's contacts, whose number
  /// then comes back ([applyNumbers]). One with no card yet is
  /// [unmatchedPrefix] and its folded name. [tasks]: the office's.
  /// [moneyAllowed]: whether this device sees the money at all.
  static Map<String, Object?> snapshot(
    PortalDatabase db,
    DateTime now, {
    String? lawyer,
    List<OfficeTask> tasks = const [],
    bool moneyAllowed = true,
  }) {
    final withMoney = givesMoney(db) && moneyAllowed;
    final out = <String, Object?>{
      'surum': 1,
      'GUNCELLEME_MS': _ms(now),
      'ayar': {'bilgi': gives(db), 'para': withMoney, 'not': takesNotes(db)},
    };
    if (!gives(db)) return out..['muvekkiller'] = const [];

    final today = DateTime(now.year, now.month, now.day);
    final entries = [
      for (final e in db.clientEntries(lawyer: lawyer))
        if (e.client == null || (!e.client!.removed && !e.client!.hatOff)) e,
    ];
    if (entries.isEmpty) return out..['muvekkiller'] = const [];

    final cases = db.cases();
    final parties = db.caseParties();
    final hearings = <String, List<PortalHearing>>{};
    for (final h in db.hearings(
      from: now,
      to: today.add(const Duration(days: days + 1)),
    )) {
      (hearings[h.caseKey] ??= []).add(h);
    }
    final deadlines = <String, List<({DateTime day, String title})>>{};
    for (final d in db.deadlines(decidedOnly: true)) {
      final key = d.record.caseKey;
      final day = DateTime.tryParse(d.day ?? '');
      if (key == null || day == null || !d.onAgenda) continue;
      if ((d.user?.done ?? false) || day.isBefore(today)) continue;
      if (day.isAfter(today.add(const Duration(days: days)))) continue;
      final title = (d.user?.titleOverride ?? '').trim().isNotEmpty
          ? d.user!.titleOverride!.trim()
          : d.record.title;
      (deadlines[key] ??= []).add((day: day, title: title));
    }
    for (final l in deadlines.values) {
      l.sort((a, b) => a.day.compareTo(b.day));
    }
    final agendaTasks = <String, List<AgendaItem>>{};
    for (final a in db.agenda()) {
      if (a.kind != 'task' || a.done || a.secret) continue;
      if (a.caseKey case final k?) (agendaTasks[k] ??= []).add(a);
    }
    final records = <String, List<ClientRecord>>{};
    for (final r in db.allClientRecords()) {
      if (!r.removed) (records[r.clientId] ??= []).add(r);
    }

    String no(String key) => cases[key]?.number ?? '';
    String court(String key) => cases[key]?.court ?? '';

    final clients = <Map<String, Object?>>[];
    for (final e in entries) {
      final c = e.client;
      final mine = {...?c?.folded, UyapWebService.fold(e.name)};
      final keys = {for (final x in e.cases) x.caseKey};
      var open = 0, appeal = 0, stopped = 0;
      final files = <Map<String, Object?>>[];
      final calendar = <Map<String, Object?>>[];
      final todo = <Map<String, Object?>>[];
      for (final x in e.cases) {
        final key = x.caseKey;
        final kase = cases[key];
        final status = kase?.status?.value ?? '';
        final stage = stageOf(status);
        switch (stage) {
          case CaseStage.open:
            open++;
          case CaseStage.appeal:
            open++;
            appeal++;
          case CaseStage.stopped:
            open++;
            stopped++;
          case CaseStage.closed:
            break;
        }
        final other = otherSide(
          parties[key] ?? const <UyapParty>[],
          x.role,
          (p) =>
              mine.contains(UyapWebService.fold(p.name)) ||
              isShortenedName(p.name),
        );
        final next = hearings[key]?.firstOrNull;
        final due = deadlines[key]?.firstOrNull;
        final docs = kase?.documents?.value ?? const [];
        final doc = docs.isEmpty ? null : docs.first;
        final note = c?.caseNotes[key];
        final openNote =
            note != null && !note.secret && note.text.trim().isNotEmpty
            ? note
            : null;
        files.add({
          'DOSYA_KEY': key,
          'NO': no(key),
          'BIRIM': court(key),
          'TUR': caseKindOf(kase?.details?.value),
          'KARSI': other?.name ?? '',
          'DURUM': stage.name,
          'DURUM_YAZI': stageLabel(status),
          'DURUSMA_MS': _ms(next?.at),
          'DURUSMA_ISLEM': next?.kind?.value ?? '',
          'SURE_MS': _ms(due?.day),
          'SURE_TUR': due?.title ?? '',
          'SON_EVRAK': doc == null
              ? ''
              : '${doc['ad'] ?? doc['evrakTuru'] ?? doc['name'] ?? ''}',
          'SON_EVRAK_MS': _ms(
            doc == null ? null : DateTime.tryParse('${doc['tarih'] ?? ''}'),
          ),
          'SON_NOT': openNote?.text.trim() ?? '',
          'SON_NOT_MS': _ms(openNote?.at),
        });
        for (final h in hearings[key] ?? const <PortalHearing>[]) {
          calendar.add({
            'TUR': 'durusma',
            'ZAMAN_MS': _ms(h.at),
            'DOSYA_KEY': key,
            'NO': no(key),
            'BIRIM': court(key),
            'ISLEM': h.kind?.value ?? '',
            'KARSI': other?.name ?? '',
            'TUTAR': '',
          });
        }
        for (final d
            in deadlines[key] ?? const <({DateTime day, String title})>[]) {
          calendar.add({
            'TUR': 'sure',
            'ZAMAN_MS': _ms(d.day),
            'DOSYA_KEY': key,
            'NO': no(key),
            'BIRIM': court(key),
            'ISLEM': d.title,
            'KARSI': other?.name ?? '',
            'TUTAR': '',
          });
        }
        for (final a in agendaTasks[key] ?? const <AgendaItem>[]) {
          todo.add({
            'IS_ID': a.id,
            'METIN': a.title,
            'DOSYA_KEY': key,
            'NO': no(key),
            'BIRIM': court(key),
            'ASAMA': 'given',
            'ASAMA_YAZI': '',
            'ONCELIK': 'normal',
            'SON_MS': _ms(a.at),
          });
        }
      }
      for (final t in tasks) {
        if (!t.open) continue;
        final tied = t.cases.where((x) => keys.contains(x.caseKey)).firstOrNull;
        if (tied == null) continue;
        todo.add({
          'IS_ID': t.id,
          'METIN': t.title,
          'DOSYA_KEY': tied.caseKey,
          'NO': tied.number.isNotEmpty ? tied.number : no(tied.caseKey),
          'BIRIM': tied.court.isNotEmpty ? tied.court : court(tied.caseKey),
          'ASAMA': t.stage.name,
          'ASAMA_YAZI': t.stage.label,
          'ONCELIK': t.priority.name,
          'SON_MS': _ms(t.dueDay),
        });
      }
      todo.sort(compareTodo);
      for (final t in todo) {
        if ((t['SON_MS']! as int) == 0) continue;
        calendar.add({
          'TUR': 'is',
          'ZAMAN_MS': t['SON_MS'],
          'DOSYA_KEY': t['DOSYA_KEY'],
          'NO': t['NO'],
          'BIRIM': t['BIRIM'],
          'ISLEM': t['METIN'],
          'KARSI': '',
          'TUTAR': '',
        });
      }

      final mineRecords = [for (final id in e.ids) ...?records[id]];
      final account = <Map<String, Object?>>[];
      if (withMoney) {
        final accounts = caseAccounts(mineRecords.where((r) => r.kind.money));
        var fee = 0, inn = 0, owed = 0, late = 0, lateCount = 0, advance = 0;
        DateTime? nextDue;
        final rows = <Map<String, Object?>>[];
        for (final a in accounts.values) {
          final plan = a.instalments(now);
          var aLate = 0, aLateCount = 0;
          DateTime? aNext;
          for (final i in plan) {
            if (i.paid) continue;
            if (i.late) {
              aLate += i.amount;
              aLateCount++;
            } else if (aNext == null || i.due.isBefore(aNext)) {
              aNext = i.due;
            }
            if (!i.late) {
              calendar.add({
                'TUR': 'taksit',
                'ZAMAN_MS': _ms(i.due),
                'DOSYA_KEY': a.caseKey,
                'NO': no(a.caseKey),
                'BIRIM': court(a.caseKey),
                'ISLEM': 'Taksit',
                'KARSI': '',
                'TUTAR': money(i.amount, a.currency),
              });
            }
          }
          rows.add(
            _accountRow(
              a.caseKey,
              no(a.caseKey),
              a.currency,
              a.feeAgreed,
              a.feeIn,
              a.feeOwed,
              aLate,
              aLateCount,
              aNext,
              a.advanceLeft,
            ),
          );
          if (a.currency == Currency.tl) {
            fee += a.feeAgreed;
            inn += a.feeIn;
            owed += a.feeOwed;
            late += aLate;
            lateCount += aLateCount;
            advance += a.advanceLeft;
            if (aNext != null && (nextDue == null || aNext.isBefore(nextDue))) {
              nextDue = aNext;
            }
          }
        }
        if (rows.isNotEmpty) {
          account
            ..add(
              _accountRow(
                '',
                '',
                Currency.tl,
                fee,
                inn,
                owed,
                late,
                lateCount,
                nextDue,
                advance,
              ),
            )
            ..addAll(rows);
        }
      }
      calendar.removeWhere((r) {
        final t = DateTime.fromMillisecondsSinceEpoch(r['ZAMAN_MS']! as int);
        return t.isBefore(today) ||
            t.isAfter(today.add(const Duration(days: days + 1)));
      });
      calendar.sort(
        (a, b) => (a['ZAMAN_MS']! as int).compareTo(b['ZAMAN_MS']! as int),
      );

      final notes = <Map<String, Object?>>[
        if (c != null && !c.noteSecret && c.note.trim().isNotEmpty)
          {
            'DOSYA_KEY': '',
            'NO': '',
            'METIN': c.note.trim(),
            'ZAMAN_MS': _ms(c.stampOf('not')),
            'TELEFON': 0,
          },
        for (final MapEntry(:key, :value)
            in c?.caseNotes.entries ?? const <MapEntry<String, CaseNote>>[])
          if (keys.contains(key) &&
              !value.secret &&
              value.text.trim().isNotEmpty)
            {
              'DOSYA_KEY': key,
              'NO': no(key),
              'METIN': value.text.trim(),
              'ZAMAN_MS': _ms(value.at),
              'TELEFON': 0,
            },
        for (final r in mineRecords)
          if (r.kind == ClientRecordKind.meeting &&
              r.text('konusulanlar').trim().isNotEmpty)
            {
              'DOSYA_KEY': r.text('dosya'),
              'NO': no(r.text('dosya')),
              'METIN': r.text('konusulanlar').trim(),
              'ZAMAN_MS': _ms(
                DateTime.tryParse(r.text('baslangic')) ?? r.created,
              ),
              'TELEFON': r.text('kanal') == 'Telefon' ? 1 : 0,
            },
      ];
      notes.sort(
        (a, b) => (b['ZAMAN_MS']! as int).compareTo(a['ZAMAN_MS']! as int),
      );

      clients.add({
        'MID': c?.id ?? '$unmatchedPrefix${e.key}',
        'AD': (c?.name ?? '').isNotEmpty ? c!.name : e.name,
        'KURUM': (c?.body ?? looksLikeBody(e.name)) ? 1 : 0,
        'NUMARALAR': {
          numberKey(c?.phone ?? ''),
          numberKey(c?.phone2 ?? ''),
        }.where((n) => n.length == 10).toList(),
        'DOSYA': e.cases.length,
        'ACIK': open,
        'ISTINAF': appeal,
        'DURDURULMUS': stopped,
        'dosyalar': files,
        'takvim': calendar,
        'isler': todo,
        'hesap': account,
        'notlar': notes.take(50).toList(),
      });
    }
    return out..['muvekkiller'] = clients;
  }

  static Map<String, Object?> _accountRow(
    String key,
    String no,
    Currency currency,
    int fee,
    int inn,
    int owed,
    int late,
    int lateCount,
    DateTime? next,
    int advance,
  ) => {
    'DOSYA_KEY': key,
    'NO': no,
    'UCRET': money(fee, currency),
    'UCRET_KURUS': fee,
    'ODENEN': money(inn, currency),
    'ODENEN_KURUS': inn,
    'KALAN': money(owed, currency),
    'KALAN_KURUS': owed,
    'GECIKEN': money(late, currency),
    'GECIKEN_KURUS': late,
    'GECIKEN_ADET': lateCount,
    'SIRADAKI_MS': _ms(next),
    'MASRAF_AVANS': money(advance, currency),
    'MASRAF_AVANS_KURUS': advance,
  };

  static const _priority = {'urgent': 0, 'high': 1, 'normal': 2};

  /// Things to do: urgent first, then by the day they are due (none last).
  static int compareTodo(Map<String, Object?> a, Map<String, Object?> b) {
    final pa = _priority[a['ONCELIK']] ?? 2, pb = _priority[b['ONCELIK']] ?? 2;
    if (pa != pb) return pa.compareTo(pb);
    final da = a['SON_MS']! as int, db = b['SON_MS']! as int;
    if (da != db) {
      if (da == 0) return 1;
      if (db == 0) return -1;
      return da.compareTo(db);
    }
    return '${a['METIN']}'.compareTo('${b['METIN']}');
  }

  // Hat's notes.

  /// Every note Hat finished (BITTI) in [folder] kept as a meeting record,
  /// and a reminder as a task; drafts Hat left for a week are let go. How
  /// many were kept.
  static Future<int> apply(
    PortalDatabase db,
    Directory folder, {
    DateTime? now,
    String lawyer = '',
  }) async {
    if (!await folder.exists()) return 0;
    final at = now ?? DateTime.now();
    final applied = _applied(db);
    var kept = 0;
    final files = [
      await for (final f in folder.list())
        if (f is File && f.path.endsWith('.json')) f,
    ];
    for (final f in files) {
      Map<String, Object?> j;
      try {
        final v = jsonDecode(await f.readAsString());
        if (v is! Map) throw const FormatException();
        j = v.cast<String, Object?>();
      } catch (_) {
        // Hat writes it whole; one it is still writing is read next time.
        if (at.difference(await f.lastModified()) > const Duration(days: 7)) {
          await _remove(f);
        }
        continue;
      }
      if (j['BITTI'] != 1 && j['BITTI'] != true) {
        if (at.difference(await f.lastModified()) > const Duration(days: 7)) {
          await _remove(f);
        }
        continue;
      }
      final hatId = '${j['HAT_ID'] ?? ''}';
      if (hatId.isEmpty || applied.contains(hatId) || !takesNotes(db)) {
        await _remove(f);
        continue;
      }
      if (keep(db, j, now: at, lawyer: lawyer)) kept++;
      applied.add(hatId);
      _setApplied(db, applied);
      await _remove(f);
    }
    return kept;
  }

  static Future<void> _remove(File f) async {
    try {
      await f.delete();
    } on FileSystemException {
      // Gone already.
    }
  }

  static List<String> _applied(PortalDatabase db) {
    try {
      final v = jsonDecode(db.meta(_appliedKey) ?? '[]');
      return [for (final x in v is List ? v : const []) '$x'];
    } catch (_) {
      return [];
    }
  }

  static void _setApplied(PortalDatabase db, List<String> ids) => db.setMeta(
    _appliedKey,
    jsonEncode(ids.length > 500 ? ids.sublist(ids.length - 500) : ids),
  );

  /// One finished note from Hat ([j], the provider's fields) kept: a meeting
  /// record ("Telefon") on each case chosen, or the client's alone; its
  /// reminder a task. False when there was nothing to keep.
  static bool keep(
    PortalDatabase db,
    Map<String, Object?> j, {
    required DateTime now,
    String lawyer = '',
  }) {
    final text = '${j['NOT'] ?? ''}'.trim();
    final remind = '${j['HATIRLAT'] ?? 'yok'}';
    if (text.isEmpty && remind == 'yok') return false;
    // A client with no card yet (no phone either: matched by name in Hat)
    // has one made for the note.
    final card = cardFor(
      db,
      '${j['MID'] ?? ''}',
      now: now,
      lawyer: lawyer.isEmpty ? null : lawyer,
    );
    if (card == null) return false;
    final start = DateTime.fromMillisecondsSinceEpoch(
      j['BASLANGIC_MS'] is int ? j['BASLANGIC_MS']! as int : _ms(now),
    );
    final seconds = j['SURE_SN'] is int ? j['SURE_SN']! as int : 0;
    final keys = '${j['DOSYA_KEYLER'] ?? ''}'
        .split(',')
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toList();
    final incoming = '${j['YON'] ?? ''}' != 'giden';
    final title = callTitle(start, seconds, incoming: incoming);
    if (text.isNotEmpty) {
      for (final key in keys.isEmpty ? const <String?>[null] : keys) {
        db.saveClientRecord(
          ClientRecord(
            id: Client.newId(),
            clientId: card.id,
            kind: ClientRecordKind.meeting,
            data: {
              'kanal': 'Telefon',
              'baslangic': start.toIso8601String(),
              if (seconds > 0)
                'bitis': start
                    .add(Duration(seconds: seconds))
                    .toIso8601String(),
              'yer': '',
              'katilanlar': '',
              'konusulanlar': text,
              'kararlar': '',
              'dosya': ?key,
              'hat': title,
            },
            created: now,
            by: lawyer,
            updated: now,
          ),
        );
      }
    }
    final remindAt = switch (remind) {
      'tarih' when j['HATIRLAT_MS'] is int && (j['HATIRLAT_MS']! as int) > 0 =>
        DateTime.fromMillisecondsSinceEpoch(j['HATIRLAT_MS']! as int),
      'durusma_once' => () {
        final hearing = db
            .hearings(from: now, to: now.add(const Duration(days: 400)))
            .where((h) => keys.isEmpty || keys.contains(h.caseKey))
            .firstOrNull;
        if (hearing == null) return null;
        final day = hearing.at.subtract(const Duration(days: 1));
        return DateTime(day.year, day.month, day.day, 9);
      }(),
      _ => null,
    };
    if (remindAt != null) {
      db.saveAgenda(
        AgendaItem(
          id: AgendaItem.newId(),
          kind: 'task',
          title: text.isEmpty
              ? 'Ara: ${card.name}'
              : '${card.name}: ${text.length > 80 ? '${text.substring(0, 80)}…' : text}',
          body: '$title\n$text'.trim(),
          at: remindAt,
          allDay: false,
          done: false,
          caseKey: keys.firstOrNull,
          updated: now,
        ),
      );
    }
    return true;
  }

  /// "Telefon görüşmesi · 04.12 10:42 · 6 dk".
  static String callTitle(DateTime start, int seconds, {bool incoming = true}) {
    String two(int n) => n.toString().padLeft(2, '0');
    final minutes = (seconds / 60).ceil();
    return [
      'Telefon görüşmesi',
      '${two(start.day)}.${two(start.month)} ${two(start.hour)}:${two(start.minute)}',
      if (seconds > 0) '$minutes dk',
      if (!incoming) 'giden',
    ].join(' · ');
  }

  // Files.

  /// `hat/` in Folio's own folder, on Android only (where Hat is).
  static Future<Directory?> folder() async {
    if (!Platform.isAndroid) return null;
    return Directory(p.join((await folioSupportDirectory()).path, 'hat'));
  }

  /// [snapshot] written to [dir]/ozet.json whole (a file put in place, so
  /// the provider never reads half of it). The same is not written again.
  static Future<bool> write(Directory dir, Map<String, Object?> snap) async {
    await dir.create(recursive: true);
    final target = File(p.join(dir.path, 'ozet.json'));
    final body = jsonEncode(snap);
    // The time aside, is it what is there?
    final bare = jsonEncode({...snap}..remove('GUNCELLEME_MS'));
    try {
      if (await target.exists()) {
        final old = jsonDecode(await target.readAsString());
        if (old is Map &&
            jsonEncode({...old}..remove('GUNCELLEME_MS')) == bare) {
          return false;
        }
      }
    } catch (_) {}
    final tmp = File(p.join(dir.path, '.ozet.json.yaziliyor'));
    await tmp.writeAsString(body, flush: true);
    await tmp.rename(target.path);
    return true;
  }

  /// The lawyer whose clients they are, as the client list finds them: the
  /// profile's name, else the name UYAP's session gives (the client page
  /// does the same), else the last one found here (the background task has
  /// no session). Without it only the cases told by hand are the lawyer's,
  /// and most clients would be left out.
  static Future<String?> lawyerName(PortalDatabase db) async {
    var name = '';
    try {
      name =
          (LawyerProfile.held ?? await LawyerProfile.load()).lawyer?.titled ??
          '';
    } catch (_) {}
    if (name.trim().isEmpty) {
      var user = '';
      try {
        user = UyapMobileApi.instance.session.value?.user ?? '';
        if (user == 'UYAP Mobil') user = '';
        if (user.trim().isEmpty) {
          user = UyapWebService.instance.session.value?.user ?? '';
        }
      } catch (_) {}
      if (user.trim().isNotEmpty) name = 'Av. ${user.trim()}';
    }
    if (name.trim().isEmpty) return db.meta(_lawyerKey);
    if (db.meta(_lawyerKey) != name) db.setMeta(_lawyerKey, name);
    return name;
  }

  /// Read and written once, now: the notes waiting kept, then what Hat may
  /// see written. For the background task and the resume of the app.
  static Future<void> runOnce(
    PortalDatabase db, {
    DateTime? now,
    bool? installed,
  }) async {
    final dir = await folder();
    if (dir == null) return;
    // Hat gone (or never there): nothing of the clients is left for it.
    if (!(installed ?? db.meta(_hereKey) == '1')) {
      final f = File(p.join(dir.path, 'ozet.json'));
      if (await f.exists()) await f.delete();
      return;
    }
    final at = now ?? DateTime.now();
    final lawyer = await lawyerName(db);
    await applyNumbers(
      db,
      Directory(p.join(dir.path, 'numara')),
      now: at,
      lawyer: lawyer,
    );
    await apply(
      db,
      Directory(p.join(dir.path, 'gelen')),
      now: at,
      lawyer: lawyer ?? '',
    );
    List<OfficeTask> tasks = const [];
    var moneyAllowed = true;
    try {
      tasks = OfficeNetwork.instance.tasks.all;
      moneyAllowed = OfficeNetwork.instance.seesMoney;
    } catch (_) {}
    await write(
      dir,
      snapshot(
        db,
        at,
        lawyer: lawyer,
        tasks: tasks,
        moneyAllowed: moneyAllowed,
      ),
    );
  }
}

/// Keeps `hat/ozet.json` current while Folio runs on Android: at start,
/// when the database changes, when the day turns, and Hat's notes kept as
/// they come.
class HatBridgeWriter {
  HatBridgeWriter._();

  static Timer? _timer;
  static (int, int)? _revision;
  static DateTime? _day;
  static bool _busy = false;

  static void start() {
    if (!Platform.isAndroid ||
        Platform.environment.containsKey('FLUTTER_TEST') ||
        _timer != null) {
      return;
    }
    unawaited(check(force: true));
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(check()),
    );
  }

  /// Written again now: a setting of it changed, or the app came back.
  static Future<void> refresh() => check(force: true);

  static Future<void> check({bool force = false}) async {
    if (_busy || !Platform.isAndroid) return;
    _busy = true;
    try {
      final db = await PortalDatabase.shared();
      final dir = await HatBridge.folder();
      if (dir == null) return;
      final wasHere = HatBridge.here;
      if (force || _revision == null) await HatBridge.lookHere(db);
      if (HatBridge.here != wasHere) force = true;
      if (force || _revision == null) await LauncherBridge.lookHere(db);
      var waiting = false;
      for (final name in const ['gelen', 'numara']) {
        final incoming = Directory(p.join(dir.path, name));
        if (await incoming.exists() && !(await incoming.list().isEmpty)) {
          waiting = true;
        }
      }
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      if (!force && !waiting && db.revision == _revision && today == _day) {
        return;
      }
      await HatBridge.runOnce(db, now: now, installed: HatBridge.here);
      await LauncherBridge.runOnce(
        db,
        now: now,
        installed: LauncherBridge.here,
      );
      _revision = db.revision;
      _day = today;
    } catch (_) {
      // The next tick tries again.
    } finally {
      _busy = false;
    }
  }
}
