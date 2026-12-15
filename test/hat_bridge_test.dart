import 'dart:convert';
import 'dart:io';

import 'package:evrak_convert/services/clients/client.dart';
import 'package:evrak_convert/services/hat/hat_bridge.dart';
import 'package:evrak_convert/services/office/office_task.dart';
import 'package:evrak_convert/services/portal/observed.dart';
import 'package:evrak_convert/services/portal/portal_case.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/portal/portal_hearing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// What Hat (the dialer) may see of a client who calls, and the notes it
// sends back (docs/HAT-ENTEGRASYONU.md). Names and numbers are made up.
void main() {
  const number = '2025/412';
  const court = 'Ankara 4. Asliye Ticaret Mahkemesi';
  final key = caseKey(number, court);
  final now = DateTime(2026, 12, 10, 10, 42);
  final hearingAt = DateTime(2026, 12, 17, 10, 30);
  late PortalDatabase db;

  Client card({
    String id = 'c1',
    String name = 'Selin Karataş',
    String phone = '0555 000 00 01',
    bool hatOff = false,
    Map<String, CaseNote> caseNotes = const {},
    String note = '',
    bool noteSecret = false,
  }) => Client(
    id: id,
    name: name,
    phone: phone,
    hatOff: hatOff,
    caseNotes: caseNotes,
    note: note,
    noteSecret: noteSecret,
    updated: DateTime(2026, 12, 1),
  );

  setUp(() {
    db = PortalDatabase.memory();
    db.mergeCases(
      [PortalCase(key: key, number: number, court: court)],
      portfolio: true,
      baseline: true,
    );
    db.setRepresentation(key, const [(ad: 'SELİN KARATAŞ', rol: 'Davacı')]);
    db.mergeHearings(PortalChannel.uyapWeb, DateTime(2026), DateTime(2027), [
      PortalHearing(
        key: hearingKey(number, court, hearingAt),
        caseKey: key,
        number: number,
        court: court,
        at: hearingAt,
        kind: Observed('Bilirkişi incelemesi', PortalChannel.uyapWeb, now),
      ),
    ], complete: true);
  });
  tearDown(() => db.dispose());

  Map<String, Object?> client(Map<String, Object?> snap) =>
      ((snap['muvekkiller']! as List).single as Map).cast<String, Object?>();

  List<Map<String, Object?>> rows(Map<String, Object?> c, String part) => [
    for (final r in c[part]! as List) (r as Map).cast<String, Object?>(),
  ];

  test('nothing given until "Hat\'a müvekkil bilgisi ver" is on', () {
    db.saveClient(card());
    final snap = HatBridge.snapshot(db, now);
    expect(snap['muvekkiller'], isEmpty);
    expect((snap['ayar']! as Map)['bilgi'], isFalse);
    expect(HatBridge.takesNotes(db), isTrue, reason: 'notes on by default');
  });

  test('a client with a phone: cases, the hearing, tasks, open notes; the '
      'last ten digits are the number', () {
    HatBridge.setGives(db, true);
    db.saveClient(
      card(
        caseNotes: {
          key: CaseNote('Bilirkişi raporu bekleniyor', DateTime(2026, 12, 2)),
        },
        note: 'Gizli müvekkil notu',
        noteSecret: true,
      ),
    );
    db.saveAgenda(
      AgendaItem(
        id: 'a1',
        kind: 'task',
        title: 'Rapora itiraz dilekçesi',
        body: '',
        at: DateTime(2026, 12, 15),
        allDay: true,
        done: false,
        caseKey: key,
        updated: now,
      ),
    );
    db.saveAgenda(
      AgendaItem(
        id: 'a2',
        kind: 'task',
        title: 'Gizli iş',
        body: '',
        at: DateTime(2026, 12, 16),
        allDay: true,
        done: false,
        caseKey: key,
        updated: now,
        secret: true,
      ),
    );
    final c = client(HatBridge.snapshot(db, now));
    expect(c['MID'], 'c1');
    expect(c['NUMARALAR'], ['5550000001']);
    expect(c['DOSYA'], 1);
    final file = rows(c, 'dosyalar').single;
    expect(file['NO'], number);
    expect(file['DURUSMA_MS'], hearingAt.millisecondsSinceEpoch);
    expect(file['DURUSMA_ISLEM'], 'Bilirkişi incelemesi');
    expect(file['SON_NOT'], 'Bilirkişi raporu bekleniyor');
    expect(
      [for (final t in rows(c, 'isler')) t['METIN']],
      ['Rapora itiraz dilekçesi'],
      reason: 'a secret task never goes',
    );
    expect([for (final t in rows(c, 'takvim')) t['TUR']], ['is', 'durusma']);
    final notes = jsonEncode(c['notlar']);
    expect(notes, contains('Bilirkişi raporu bekleniyor'));
    expect(notes, isNot(contains('Gizli')), reason: 'secret notes never go');
    expect(c['hesap'], isEmpty, reason: 'money is off by default');
  });

  test('a secret case note and a client kept out of Hat give nothing', () {
    HatBridge.setGives(db, true);
    db.saveClient(
      card(
        caseNotes: {
          key: CaseNote(
            'Gizli dosya notu',
            DateTime(2026, 12, 2),
            secret: true,
          ),
        },
      ),
    );
    final c = client(HatBridge.snapshot(db, now));
    expect(rows(c, 'dosyalar').single['SON_NOT'], '');
    expect(jsonEncode(c), isNot(contains('Gizli dosya notu')));

    db.saveClient(card(hatOff: true));
    expect(HatBridge.snapshot(db, now)['muvekkiller'], isEmpty);
  });

  test('office tasks: open ones only, urgent first, then by the day due', () {
    HatBridge.setGives(db, true);
    db.saveClient(card());
    OfficeTask task(
      String id,
      String title,
      TaskPriority priority,
      DateTime? due, {
      bool cancelled = false,
    }) => OfficeTask(
      id: id,
      title: title,
      by: 'd1',
      byName: 'Av. Deniz Kaya',
      assignees: const {'d2': 'Stajyer'},
      createdAt: DateTime(2026, 12, 1),
      due: due,
      priority: priority,
      cases: [TaskCase(caseKey: key, number: number, court: court)],
      events: [
        if (cancelled)
          TaskEvent(
            id: 'e-$id',
            kind: TaskEventKind.cancelled,
            at: DateTime(2026, 12, 2),
            by: 'd1',
            byName: 'Av. Deniz Kaya',
          ),
      ],
    );
    final c = client(
      HatBridge.snapshot(
        db,
        now,
        tasks: [
          task('t1', 'Tanık listesini ver', TaskPriority.normal, null),
          task(
            't2',
            'Masraf avansını yatır',
            TaskPriority.high,
            DateTime(2026, 12, 20),
          ),
          task(
            't3',
            'Bilirkişi raporuna itiraz',
            TaskPriority.urgent,
            DateTime(2026, 12, 15),
          ),
          task(
            't4',
            'İptal edilen iş',
            TaskPriority.urgent,
            null,
            cancelled: true,
          ),
        ],
      ),
    );
    final todo = rows(c, 'isler');
    expect(
      [for (final t in todo) t['METIN']],
      [
        'Bilirkişi raporuna itiraz',
        'Masraf avansını yatır',
        'Tanık listesini ver',
      ],
    );
    expect(todo.first['ONCELIK'], 'urgent');
    expect(todo.first['ASAMA_YAZI'], 'Verildi');
    expect(
      jsonEncode(todo),
      isNot(contains('Stajyer')),
      reason: 'who it is given to stays in Folio',
    );
  });

  test('money only when allowed, and only on a device that sees it', () {
    HatBridge.setGives(db, true);
    db.saveClient(card());
    db.saveClientRecord(
      ClientRecord(
        id: 'f1',
        clientId: 'c1',
        kind: ClientRecordKind.fee,
        data: {
          'dosya': key,
          'tutar': 85000 * 100,
          'taksitler': [
            {
              'tarih': DateTime(2026, 11, 1).toIso8601String(),
              'tutar': 40000 * 100,
            },
            {
              'tarih': DateTime(2027, 1, 1).toIso8601String(),
              'tutar': 45000 * 100,
            },
          ],
        },
        created: DateTime(2026, 3, 12),
        by: 'Av. Deniz Kaya',
        updated: DateTime(2026, 3, 12),
      ),
    );
    expect(client(HatBridge.snapshot(db, now))['hesap'], isEmpty);
    HatBridge.setGivesMoney(db, true);
    expect(
      client(HatBridge.snapshot(db, now, moneyAllowed: false))['hesap'],
      isEmpty,
    );
    final account = rows(client(HatBridge.snapshot(db, now)), 'hesap');
    expect(account.first['DOSYA_KEY'], '', reason: 'the sum first');
    expect(account.first['KALAN_KURUS'], 85000 * 100);
    expect(account.first['GECIKEN_ADET'], 1);
    expect(account.first['GECIKEN'], '40.000 TL');
  });

  test('the card keeps "not in Hat" through JSON and a save', () {
    final off = card(hatOff: true);
    final back = Client.fromJson(jsonDecode(jsonEncode(off.toJson())))!;
    expect(back.hatOff, isTrue);
    expect(
      card().toJson().containsKey('hatKapali'),
      isFalse,
      reason: 'written only when off',
    );
    db.saveClient(card());
    final saved = db.clientCards().single;
    db.saveClient(saved.copyWith(hatOff: true));
    expect(
      db.clientCards().single.hatOff,
      isTrue,
      reason: 'turned off on the card, kept so',
    );
  });

  group('notes from Hat', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hat-gelen-');
      db.saveClient(card());
    });
    tearDown(() => dir.delete(recursive: true));

    void draft(String id, Map<String, Object?> j) =>
        File(p.join(dir.path, '$id.json')).writeAsStringSync(jsonEncode(j));

    final start = DateTime(2026, 12, 10, 10, 42);
    Map<String, Object?> note({
      String hatId = 'h1',
      String keys = '',
      bool done = true,
      String remind = 'yok',
    }) => {
      'MID': 'c1',
      'HAT_ID': hatId,
      'DOSYA_KEYLER': keys,
      'NOT': 'Rapora itiraz için belge getirecek',
      'BASLANGIC_MS': start.millisecondsSinceEpoch,
      'SURE_SN': 360,
      'YON': 'gelen',
      'HATIRLAT': remind,
      if (done) 'BITTI': 1,
    };

    test(
      'a finished note is a phone meeting record on its case, once',
      () async {
        draft('1', note(keys: key));
        draft('2', note(hatId: 'h2', done: false));
        expect(await HatBridge.apply(db, dir, now: now), 1);
        final meeting = db
            .allClientRecords()
            .where((r) => r.kind == ClientRecordKind.meeting)
            .single;
        expect(meeting.clientId, 'c1');
        expect(meeting.text('kanal'), 'Telefon');
        expect(meeting.text('dosya'), key);
        expect(
          meeting.text('konusulanlar'),
          'Rapora itiraz için belge getirecek',
        );
        expect(meeting.text('hat'), 'Telefon görüşmesi · 10.12 10:42 · 6 dk');
        expect(File(p.join(dir.path, '1.json')).existsSync(), isFalse);
        expect(
          File(p.join(dir.path, '2.json')).existsSync(),
          isTrue,
          reason: 'still being written in the call',
        );

        draft('3', note(keys: key));
        expect(
          await HatBridge.apply(db, dir, now: now),
          0,
          reason: 'the same HAT_ID is not kept twice',
        );
      },
    );

    test('"duruşmadan önce": a task the day before the hearing', () async {
      draft('1', note(keys: key, remind: 'durusma_once'));
      await HatBridge.apply(db, dir, now: now);
      final task = db.agenda().where((a) => a.kind == 'task').single;
      expect(task.at, DateTime(2026, 12, 16, 9));
      expect(task.caseKey, key);
    });

    test('nothing kept while "Hat\'tan görüşme notu al" is off', () async {
      HatBridge.setTakesNotes(db, false);
      draft('1', note(keys: key));
      expect(await HatBridge.apply(db, dir, now: now), 0);
      expect(db.allClientRecords(), isEmpty);
    });
  });

  group('matching with the contacts (UYAP gives no phones)', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('hat-numara-');
      HatBridge.setGives(db, true);
    });
    tearDown(() => dir.delete(recursive: true));

    void sent(String id, String mid, String number) =>
        File(p.join(dir.path, '$id.json'))
            .writeAsStringSync(jsonEncode({'MID': mid, 'NUMARA': number}));

    test('a client with no card nor phone is given, its cases with it', () {
      final c = client(HatBridge.snapshot(db, now));
      expect(c['MID'], startsWith(HatBridge.unmatchedPrefix));
      expect(c['AD'], 'SELİN KARATAŞ');
      expect(c['NUMARALAR'], isEmpty);
      expect(c['DOSYA'], 1);
      expect(rows(c, 'takvim').single['TUR'], 'durusma');
    });

    test('a card with no phone is given too', () {
      db.saveClient(card(phone: ''));
      final c = client(HatBridge.snapshot(db, now));
      expect(c['MID'], 'c1');
      expect(c['NUMARALAR'], isEmpty);
    });

    test('a matched number makes the card and is its phone', () async {
      final mid = client(HatBridge.snapshot(db, now))['MID']! as String;
      sent('00000001', mid, '+90 532 418 22 61');
      expect(await HatBridge.applyNumbers(db, dir, now: now), 1);
      final made = db.clientCards().single;
      expect(made.name, 'SELİN KARATAŞ');
      expect(made.phone, '+90 532 418 22 61');
      expect(dir.listSync(), isEmpty);
      final c = client(HatBridge.snapshot(db, now));
      expect(c['MID'], made.id);
      expect(c['NUMARALAR'], ['5324182261']);
      expect(c['DOSYA'], 1, reason: 'the cases stay with the new card');
    });

    test('a second number goes to the second phone; a third is left', () {
      final c = card(phone: '0555 000 00 01');
      expect(HatBridge.withNumber(c, '05550000001'), isNull);
      final two = HatBridge.withNumber(c, '0532 418 22 61')!;
      expect(two.phone2, '0532 418 22 61');
      expect(HatBridge.withNumber(two, '0505 771 00 00'), isNull);
      expect(HatBridge.withNumber(c, '123'), isNull);
    });

    test('nothing written while "bilgi ver" is off', () async {
      db.saveClient(card(phone: ''));
      HatBridge.setGives(db, false);
      sent('00000001', 'c1', '05324182261');
      expect(await HatBridge.applyNumbers(db, dir, now: now), 0);
      expect(db.clientCard('c1')!.phone, '');
      expect(dir.listSync(), isEmpty);
    });

    test('a note for a client with no card yet makes the card', () {
      final mid = client(HatBridge.snapshot(db, now))['MID']! as String;
      expect(
        HatBridge.keep(db, {
          'MID': mid,
          'HAT_ID': 'h9',
          'NOT': 'Vekaletname getirecek',
          'BITTI': 1,
        }, now: now),
        isTrue,
      );
      final made = db.clientCards().single;
      expect(db.allClientRecords().single.clientId, made.id);
    });

    test('"Ayır" takes the number off the card', () async {
      db.saveClient(card(phone: '0532 418 22 61'));
      File(p.join(dir.path, '00000002.json')).writeAsStringSync(
        jsonEncode({'MID': 'c1', 'NUMARA': '05324182261', 'SIL': 1}),
      );
      expect(await HatBridge.applyNumbers(db, dir, now: now), 1);
      expect(db.clientCard('c1')!.phone, '');
      expect(client(HatBridge.snapshot(db, now))['NUMARALAR'], isEmpty);
    });

    test('a body is told from a person', () {
      expect(HatBridge.looksLikeBody('DENİZ LOJİSTİK A.Ş.'), isTrue);
      expect(HatBridge.looksLikeBody('Ankara Büyükşehir Belediyesi'), isTrue);
      expect(HatBridge.looksLikeBody('RECEP ALTIN'), isFalse);
      expect(HatBridge.looksLikeBody('AYLA TAŞ'), isFalse);
    });
  });

  test('numbers by their last ten digits', () {
    expect(HatBridge.numberKey('+90 555 000 00 01'), '5550000001');
    expect(HatBridge.numberKey('0555 000 00 01'), '5550000001');
    expect(HatBridge.numberKey('555 000 00 01'), '5550000001');
  });
}
