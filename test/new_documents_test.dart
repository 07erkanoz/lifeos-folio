import 'dart:convert';
import 'dart:io';

import 'package:evrak_convert/services/platform/system_notices.dart';
import 'package:evrak_convert/services/portal/observed.dart' show caseKey;
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/portal/uyap_notice_alerts.dart';
import 'package:evrak_convert/services/uyap/case_news.dart';
import 'package:evrak_convert/services/uyap/uyap_case_store.dart';
import 'package:evrak_convert/services/uyap/uyap_pace.dart';
import 'package:evrak_convert/services/uyap/uyap_web_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/clear.dart';

class _Told implements SystemNotices {
  final said = <({String title, String body, String? payload})>[];

  @override
  void Function(String payload)? onOpen;

  @override
  Future<bool> shown({
    required int id,
    required String title,
    required String body,
    String? payload,
    bool ask = true,
  }) async {
    said.add((title: title, body: body, payload: payload));
    return true;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
    bool ask = true,
  }) => shown(id: id, title: title, body: body, payload: payload);

  @override
  Future<void> askLeave() async {}

  @override
  Future<void> prepare() async {}
}

/// Which documents are new to a case, and the word of them.
void main() {
  const court = 'Antalya 3. Asliye Hukuk Mahkemesi';
  late Directory dir;
  late UyapCaseStore store, phone;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('folio_yeni_');
    store = UyapCaseStore(directory: Directory('${dir.path}/pc'));
    phone = UyapCaseStore(directory: Directory('${dir.path}/telefon'));
  });
  tearDown(() => clear(dir));

  String day(DateTime d) =>
      '${'${d.day}'.padLeft(2, '0')}/${'${d.month}'.padLeft(2, '0')}/${d.year}';
  final now = DateTime.now();
  DateTime ago(int days) => now.subtract(Duration(days: days));

  UyapCaseDocument doc(
    String key,
    DateTime approved, {
    String type = 'Duruşma Zaptı',
    int attached = 0,
  }) => UyapCaseDocument(
    key: key,
    documentId: '',
    caseId: '',
    type: type,
    number: key,
    approved: day(approved),
    sender: court,
    description: '',
    attachments: [
      for (var i = 0; i < attached; i++)
        UyapCaseDocument(
          key: '$key:ek:$i',
          documentId: '',
          caseId: '',
          type: type,
          number: '',
          approved: '',
          sender: '',
          description: '',
          parentKey: key,
        ),
    ],
  );

  Future<UyapCaseRecord> keep(
    List<UyapCaseDocument> documents, {
    DateTime? at,
    String number = '2025/412',
  }) => store.keep(
    target: UyapCase('x', number, 'h3', court),
    details: const UyapCaseDetails(),
    parties: const [UyapParty('A', 'Davacı', '', '')],
    documents: UyapCaseDocuments(documents),
    now: at,
  );

  test('the setup reads the parties first, the documents after: the old '
      'list is not new, what came since is', () async {
    await keep(const [], at: ago(20));
    final old = [for (var i = 0; i < 40; i++) doc('$i', ago(300), attached: 3)];
    final first = await keep(old, at: ago(20));
    expect(first.fresh, isEmpty);
    final second = await keep([...old, doc('41', ago(1), attached: 1)]);
    expect(second.fresh, {'41', '41:ek:0'});
  });

  test('a case kept with no document, one filed since: new', () async {
    await keep(const [], at: ago(10));
    expect((await keep([doc('1', ago(2))])).fresh, {'1'});
  });

  test('the list come whole after one given in part is not news; a few old '
      'ones shown now are', () async {
    final known = [doc('1', ago(400))];
    await keep(known, at: ago(5));
    final whole = [
      ...known,
      for (var i = 2; i < 60; i++) doc('$i', ago(300)),
      doc('70', ago(1)),
    ];
    expect((await keep(whole, at: ago(4))).fresh, {'70'});
    expect((await keep([...whole, doc('71', ago(200))])).fresh, {'70', '71'});
  });

  test('what an earlier Folio marked wrongly is put right as it is read, '
      'once', () async {
    final documents = [
      for (var i = 0; i < 30; i++) doc('$i', ago(200), attached: 2),
      doc('30', ago(3)),
    ];
    final record = UyapCaseRecord(
      court: court,
      number: '2025/412',
      fetchedAt: ago(1),
      previousFetchedAt: ago(20),
      documents: documents,
      fresh: {
        for (final d in documents) ...[
          d.key,
          for (final a in d.attachments) a.key,
        ],
      },
    );
    final json = jsonDecode(jsonEncode(record.toJson())) as Map;
    final before = {...json.cast<String, Object?>()}..remove('yeniKural');
    expect(UyapCaseRecord.fromJson(before).fresh, {'30'});
    // Kept by this one: taken as it says.
    expect(
      UyapCaseRecord.fromJson(json.cast<String, Object?>()).fresh,
      hasLength(91),
    );
  });

  test('from another own device: what came is new here too, what was looked '
      'at on either is not', () async {
    final heard = <CaseNews>[];
    final sub = UyapCaseStore.news.listen(heard.add);
    addTearDown(sub.cancel);
    Future<Map<String, Object?>> shared() async =>
        (await store.recordToShare(UyapCaseStore.keyOf(court, '2025/412')))!;
    final one = doc('1', ago(90));
    await keep([one], at: ago(9));
    await phone.adopt(await shared());
    await pumpEventQueue();
    expect(heard, isEmpty, reason: 'the first keeping alike tells nothing');
    final two = doc('2', ago(1));
    await keep([one, two], at: ago(1));
    await pumpEventQueue();
    expect(heard, isEmpty, reason: 'the lawyer opened it on the computer');
    await phone.adopt(await shared());
    await pumpEventQueue();
    expect(heard.single.documents.single.key, '2');
    var there = (await phone.load(court, '2025/412'))!;
    expect(there.fresh, {'2'});
    // Looked at on the phone; the computer's next record does not bring
    // it back.
    there = await phone.seen(there, '2');
    await keep([one, two, doc('3', ago(0))]);
    await phone.adopt(await shared());
    expect((await phone.load(court, '2025/412'))!.fresh, {'3'});
  });

  test('told: a sync\'s documents, not the clerk\'s slips and receipts, one '
      'word for many', () async {
    final told = _Told();
    final db = PortalDatabase.memory();
    addTearDown(db.dispose);
    final teller = CaseNewsTeller(() async => db, notices: told)..start();
    addTearDown(teller.dispose);
    Future<void> sync(String number, List<UyapCaseDocument> documents) =>
        UyapPace.background(() => keep(documents, number: number));

    final one = doc('1', ago(90));
    for (final n in ['2025/412', '2026/118']) {
      await keep([one], number: n, at: ago(2));
    }
    await sync('2025/412', [
      one,
      doc('2', ago(1), type: 'Tebliğ Mazbatası'),
      doc('3', ago(1), type: 'Tahsilat Makbuzu'),
    ]);
    await pumpEventQueue();
    await teller.tell();
    expect(told.said, isEmpty);

    await sync('2025/412', [
      one,
      doc('2', ago(1), type: 'Tebliğ Mazbatası'),
      doc('3', ago(1), type: 'Tahsilat Makbuzu'),
      doc('4', ago(1), type: 'Bilirkişi Raporu'),
    ]);
    await pumpEventQueue();
    await teller.tell();
    expect(told.said.single.title, '2025/412 dosyasına yeni evrak');
    expect(told.said.single.body, 'Bilirkişi Raporu · $court');
    expect(told.said.single.payload, 'evrak:${caseKey('2025/412', court)}');

    told.said.clear();
    await sync('2025/412', [
      one,
      doc('4', ago(1), type: 'Bilirkişi Raporu'),
      doc('5', ago(0), type: 'Beyan Dilekçesi'),
    ]);
    await sync('2026/118', [one, doc('2', ago(0), type: 'Gerekçeli Karar')]);
    await pumpEventQueue();
    await teller.tell();
    expect(told.said.single.title, '2 dosyaya 2 yeni evrak');
    expect(
      told.said.single.body,
      '2025/412: Beyan Dilekçesi\n2026/118: Gerekçeli Karar',
    );

    // Only that something came, when the lawyer wants it so; nothing when
    // turned off.
    told.said.clear();
    const UyapNoticeAlerts(details: false).save(db);
    await sync('2026/118', [one, doc('3', ago(0))]);
    await pumpEventQueue();
    await teller.tell();
    expect(told.said.single.body, 'Dosyalarınıza yeni evrak geldi');
    told.said.clear();
    const UyapNoticeAlerts(documents: false).save(db);
    expect(UyapNoticeAlerts.of(db).documents, isFalse);
    await sync('2026/118', [one, doc('3', ago(0)), doc('4', ago(0))]);
    await pumpEventQueue();
    await teller.tell();
    expect(told.said, isEmpty);
  });
}
