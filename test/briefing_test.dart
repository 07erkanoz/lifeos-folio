import 'package:evrak_convert/services/portal/briefing.dart';
import 'package:evrak_convert/services/portal/observed.dart';
import 'package:evrak_convert/services/portal/portal_case.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/portal/portal_deadline.dart';
import 'package:evrak_convert/services/portal/portal_hearing.dart';
import 'package:evrak_convert/services/portal/uyap_notice.dart';
import 'package:evrak_convert/services/uets/uets_api.dart';
import 'package:evrak_convert/services/uyap/uyap_case_data.dart';
import 'package:evrak_convert/services/uyap/uyap_case_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const civil = 'Antalya 3. Asliye Hukuk Mahkemesi';
  const labour = 'Antalya 2. İş Mahkemesi';
  const lawyer = 'Av. Deniz Kaya';
  final now = DateTime(2026, 12, 24, 8, 40);
  late PortalDatabase db;

  setUp(() {
    db = PortalDatabase.memory();
    db.setMeta('hearings_at:uyapWeb', DateTime(2026, 12, 24, 8).toString());
  });
  tearDown(() => db.dispose());

  UyapCaseDocument doc(
    String key,
    String type,
    String approved, {
    String sender = '',
  }) => UyapCaseDocument(
    key: key,
    documentId: '',
    caseId: '',
    type: type,
    number: key,
    approved: approved,
    sender: sender,
    description: '',
  );

  UyapCaseRecord kase(
    String number, {
    String court = civil,
    List<UyapCaseDocument> documents = const [],
    Set<String> fresh = const {},
    String state = '',
  }) {
    db.mergeCases([PortalCase.create(number: number, court: court)]);
    return UyapCaseRecord(
      court: court,
      number: number,
      fetchedAt: DateTime(2026, 12, 24, 8),
      documents: documents,
      fresh: fresh,
      details: UyapCaseDetails(state: state),
    );
  }

  void hearing(String number, DateTime at, {String court = civil}) =>
      db.mergeHearings(PortalChannel.uyapWeb, at, at, [
        PortalHearing.create(number: number, court: court, at: at),
      ], complete: false);

  Briefing build(List<UyapCaseRecord> records) => buildBriefing(
    db,
    records: records,
    now: now,
    lawyer: lawyer,
    side: (key) => key == caseKey('2025/1', civil) ? 'Ayşe Kara (davacı)' : '',
    writable: (key) => key == caseKey('2025/1', civil),
  );
  String say(Briefing b) => [for (final p in b.sentence) p.text].join().trim();
  List<String> titles(BriefingGroup g) => [for (final i in g.items) i.title];

  test('new documents: a decision first; the lawyer\'s own and the clerk\'s '
      'slips are counted, not told', () {
    final b = build([
      kase(
        '2025/1',
        documents: [
          doc(
            'a',
            'Beyan Dilekçesi',
            '22/12/2026 10:00',
            sender: 'Av. ALİ VELİ',
          ),
          doc('b', 'Müzekkere Cevabı', '21/12/2026 10:00'),
          doc(
            'c',
            'Beyan Dilekçesi',
            '22/12/2026 11:00',
            sender: 'Av. DENİZ KAYA',
          ),
          doc('d', 'Tebligat Mazbatası', '22/12/2026 11:00'),
          doc('e', 'Tensip Zaptı', '01/12/2026 11:00'),
        ],
        fresh: {'a', 'b', 'c', 'd'},
      ),
      kase(
        '2025/2',
        documents: [doc('k', 'Gerekçeli Karar', '20/12/2026 10:00')],
        fresh: {'k'},
      ),
      kase(
        '2025/3',
        documents: [doc('h', 'Avukat Portal Haciz Talebi', '22/12/2026 10:00')],
        fresh: {'h'},
      ),
    ]);
    expect(
      [for (final i in b.news) i.title],
      ['Gerekçeli Karar', 'Beyan Dilekçesi ve 1 evrak'],
    );
    expect(b.own, 2);
    expect(b.routine, 1);
    final second = b.news.last;
    expect(second.when, '22 Ara');
    expect(second.line, '2025/1, Antalya 3. Asliye Hukuk');
    expect(second.place, contains('Müvekkil Ayşe Kara (davacı)'));
    expect([for (final l in second.lines) l.document], ['a', 'b']);
    // Read, only what is listed: not the slip nor the lawyer's own.
    expect(second.read, {'a', 'b'});
    // No deadline is kept for the decision: said so, not said to be served.
    expect(b.news.first.text, contains('kayıtlı süre yok'));
    expect(say(b), startsWith('İki dosyanızda yenilik var.'));
    // Told already: not once more among the days ahead.
    expect(b.groups, hasLength(1));
  });

  test('what is older than a week stands after the week\'s, uncounted; an old '
      'notice of UETS is not told', () {
    UetsMessage notice(String id, DateTime sent, String subject) =>
        UetsMessage(id: id, subject: subject, sender: civil, sent: sent);
    db.mergeNotices([
      notice('1', DateTime(2026, 12, 22, 10), '$civil [2025/1] [Ara Karar]'),
      notice('2', DateTime(2026, 6, 1, 10), '$civil [2025/1] [Ara Karar]'),
    ]);
    final b = build([
      kase(
        '2025/2',
        documents: [doc('k', 'Gerekçeli Karar', '02/12/2026 10:00')],
        fresh: {'k'},
      ),
      kase(
        '2025/1',
        documents: [doc('a', 'Beyan Dilekçesi', '21/12/2026 10:00')],
        fresh: {'a'},
      ),
    ]);
    expect(
      [for (final i in b.news) i.title],
      ['Okunmamış tebligat: Ara Karar', 'Beyan Dilekçesi', 'Gerekçeli Karar'],
    );
    expect(b.recent, 2);
    expect(say(b), startsWith('Bir dosyanızda yenilik var.'));
  });

  test('a decision looked at stays until a deadline is kept, or it is put '
      'aside', () {
    final record = kase(
      '2025/2',
      documents: [doc('k', 'Gerekçeli Karar', '20/12/2026 10:00')],
    );
    var b = build([record]);
    expect(titles(b.groups.last), ['Karar var, süre kaydı yok']);
    setBriefingDone(db, b.groups.last.items.single.dismiss, now: now);
    expect(build([record]).groups, hasLength(1));
    setBriefingDone(db, b.groups.last.items.single.dismiss, done: false);
    db.saveAgenda(
      AgendaItem(
        id: 's',
        kind: 'deadline',
        title: 'İstinaf',
        at: DateTime(2027, 1, 20),
        allDay: true,
        caseKey: caseKey('2025/2', civil),
        updated: now,
      ),
    );
    b = build([record]);
    expect(b.groups, hasLength(1), reason: 'the deadline is a month off');
  });

  DeadlineRecord record(
    String id,
    String owner, {
    String title = 'İstinaf',
    String start = '2026-12-17',
    String due = '2026-12-31',
  }) => DeadlineRecord(
    id: 'uets:n1:r:$id',
    noticeId: 'n1',
    caseKey: caseKey('2025/1', civil),
    ruleId: id,
    title: title,
    law: 'HMK 345',
    startEvent: 'teblig',
    startDay: start,
    rawDay: due,
    dueDay: due,
    state: 'aday',
    ownership: owner,
    reasons: const [],
    evidence: const {},
    engine: 1,
    calendar: 1,
    inputs: 'x',
    updated: now,
  );

  test('only a deadline of the decision itself, taken off or not, speaks for '
      'it', () {
    final decided = kase(
      '2025/1',
      documents: [doc('k', 'Gerekçeli Karar', '10/12/2026 10:00')],
    );
    bool warned() => [
      for (final g in build([decided]).groups) ...titles(g),
    ].contains('Karar var, süre kaydı yok');
    void only(DeadlineRecord r) {
      db.replaceNoticeDeadlines('n1', [r]);
      db.saveDeadlineUser(DeadlineUser(deadlineId: r.id, dismissed: true));
    }

    only(record('a', 'olasiBizim', title: 'Bilirkişi raporuna itiraz'));
    expect(warned(), isTrue, reason: 'another paper\'s');
    only(record('b', 'olasiBizim', start: '2026-12-01', due: '2026-12-15'));
    expect(warned(), isTrue, reason: 'an earlier decision\'s');
    only(record('c', 'olasiBizim'));
    expect(warned(), isFalse, reason: 'this one\'s, decided on');
  });

  test('today: hearings with the last record and what came since', () {
    hearing('2025/1', DateTime(2026, 12, 24, 10, 30));
    hearing('2025/9', DateTime(2026, 12, 24, 13, 45), court: labour);
    final b = build([
      kase(
        '2025/1',
        documents: [
          doc('z', 'Duruşma Zaptı', '04/11/2026 10:00'),
          doc('y', 'Tapu Yazısı', '18/12/2026 10:00'),
          doc('x', 'Tebligat Mazbatası', '18/12/2026 10:00'),
        ],
      ),
    ]);
    expect(b.groups.first.title, 'Bugün');
    final first = b.groups.first.items.first;
    expect(first.when, '10:30');
    expect(first.title, 'Duruşma, Ayşe Kara');
    expect(first.text, '4 Kasım tarihli zapt dosyada.');
    expect([for (final l in first.lines) l.document], ['y']);
    expect(
      [for (final a in first.actions) a.label],
      ['Dosyayı aç', 'Zaptı aç', 'Ajandada gör', 'Müvekkile yaz'],
    );
    final second = b.groups.first.items.last;
    expect(second.text, 'Bu dosyanın evrak listesi henüz alınmadı.');
    expect([
      for (final a in second.actions) a.label,
    ], isNot(contains('Müvekkile yaz')));
    expect(say(b), 'Bugün iki duruşmanız var, ilki 10:30’da.');
  });

  test('a hearing whose hour is past is not said to have been held', () {
    hearing('2025/1', DateTime(2026, 12, 24, 8, 30));
    hearing('2025/1', DateTime(2027, 2, 17, 11));
    final b = build([kase('2025/1')]);
    final i = b.groups.first.items.single;
    expect(i.heading, 'Duruşma saati geçti');
    expect(i.text, contains('henüz görünmüyor'));
    expect(i.text, contains('Yeni gün 17 Şubat 2027 Çarşamba 11:00'));
    expect(say(b), 'Bugünkü duruşmanızın saati geçti.');
  });

  test('none today: the next one is said, however far', () {
    hearing('2025/1', DateTime(2027, 1, 19, 9, 5));
    final b = build([kase('2025/1')]);
    expect(b.groups.first.items, isEmpty);
    expect(
      say(b),
      'Bugün duruşmanız ve dolan süreniz yok. '
      'Sıradaki duruşma 19 Ocak 2027 Salı 09:05.',
    );
    expect(titles(b.groups.last), ['Duruşma, Ayşe Kara']);
  });

  test('two courts within two hours are pointed out, one court is not', () {
    final day = DateTime(2027, 1, 13);
    hearing('2025/1', day.add(const Duration(hours: 9, minutes: 40)));
    hearing('2025/9', day.add(const Duration(hours: 10)), court: labour);
    final same = DateTime(2027, 1, 14);
    hearing('2025/3', same.add(const Duration(hours: 9)));
    hearing('2025/4', same.add(const Duration(hours: 9, minutes: 20)));
    final b = build([]);
    expect(titles(b.groups.last).where((t) => t.contains('arayla')), [
      'İki duruşma 20 dakika arayla',
    ]);
  });

  test('a day moved and cases closed; put aside, they stay away', () {
    final key = caseKey('2025/1', civil);
    final from = DateTime.now().add(const Duration(days: 20));
    hearing('2025/1', from);
    db.mergeHearings(
      PortalChannel.uyapWeb,
      from.subtract(const Duration(days: 1)),
      from.add(const Duration(days: 1)),
      [
        PortalHearing.create(
          number: '2025/1',
          court: civil,
          at: from.add(const Duration(days: 40)),
        ),
      ],
      complete: true,
    );
    final records = [
      kase('2025/1'),
      for (var i = 1; i <= 3; i++)
        kase(
          '2024/$i',
          court: 'Antalya 5. İcra Dairesi',
          state: 'Kapalı (Takipsizlik)(0$i/12/2026)',
        ),
      kase('2020/7', state: 'Kapalı (Karar)(01/02/2024)'),
    ];
    Briefing made() => buildBriefing(
      db,
      records: records,
      now: DateTime.now().isAfter(now) ? DateTime.now() : now,
    );
    final b = made();
    final moved = b.news.firstWhere((i) => i.caseKey == key);
    expect(moved.title, 'Duruşma günü değişti');
    final closed = build(records).news.firstWhere((i) => i.id == 'kapanan');
    expect(closed.title, '3 dosya kapandı');
    expect(closed.line, 'Takipsizlikten');
    expect(closed.lines, hasLength(3));
    setBriefingDone(db, [...moved.dismiss, ...closed.dismiss], now: now);
    expect(build(records).news, isEmpty);
  });

  test(
    'every new document is listed; one too old to be is not marked read',
    () {
      final b = build([
        kase(
          '2025/1',
          documents: [
            for (var i = 1; i <= 12; i++)
              doc('d$i', 'Beyan Dilekçesi', '22/12/2026 10:${10 + i}'),
            doc('eski', 'Beyan Dilekçesi', '01/03/2026 10:00'),
          ],
          fresh: {for (var i = 1; i <= 12; i++) 'd$i', 'eski'},
        ),
      ]);
      final item = b.news.single;
      expect(item.lines, hasLength(12));
      expect(item.read, {for (final l in item.lines) l.document});
    },
  );

  test('a decision known from before is still warned of when something else '
      'comes to its case', () {
    final b = build([
      kase(
        '2025/1',
        documents: [
          doc('k', 'Gerekçeli Karar', '10/12/2026 10:00'),
          doc('d', 'Beyan Dilekçesi', '22/12/2026 10:00'),
        ],
        fresh: {'d'},
      ),
    ]);
    expect(b.news.single.title, 'Beyan Dilekçesi');
    expect(b.news.single.text, isNot(contains('süre yok')));
    expect(titles(b.groups.last), ['Karar var, süre kaydı yok']);
  });

  test(
    'done is taken back, on a row of the agenda and a notice\'s deadline',
    () {
      kase('2025/1');
      db.saveAgenda(
        AgendaItem(
          id: 's',
          kind: 'deadline',
          title: 'Cevap',
          at: DateTime(2026, 12, 28),
          allDay: true,
          updated: now,
        ),
      );
      db.replaceNoticeDeadlines('n1', [record('a', 'olasiBizim')]);
      db.confirmDeadline('uets:n1:r:a', now: now);
      for (final id in ['s', 'uets:n1:r:a']) {
        AgendaItem row() => db.agenda().singleWhere((i) => i.id == id);
        final undo = finishAgenda(db, row());
        expect(row().done, isTrue, reason: id);
        undo();
        expect(row().done, isFalse, reason: id);
      }
      expect(db.deadline('uets:n1:r:a')!.user!.manualDay, isNull);
    },
  );

  test('a hearing taken off the list did not move to one listed beside it '
      'all along', () {
    final today = DateTime.now();
    DateTime on(int n) => DateTime(today.year, today.month, today.day + n, 10);
    PortalHearing at(int n) =>
        PortalHearing.create(number: '2025/1', court: civil, at: on(n));
    void listed(List<PortalHearing> all, {DateTime? when}) => db.mergeHearings(
      PortalChannel.uyapWeb,
      on(1),
      on(90),
      all,
      complete: true,
      now: when,
    );
    BriefingItem told(DateTime when) =>
        buildBriefing(db, records: [kase('2025/1')], now: when).news.single;

    // Both known for days, then the first is gone.
    listed([at(20), at(60)], when: today.subtract(const Duration(days: 5)));
    listed([at(60)]);
    final gone = told(DateTime.now());
    expect(gone.title, 'Duruşma UYAP listesinden kalktı');
    expect(gone.text, contains('sıradaki duruşması'));
    expect(gone.text, isNot(contains('yerine')));
    expect(gone.hearing, isNull);
    // One that comes to the list after it is the new day.
    listed([at(40), at(60)]);
    final moved = told(DateTime.now());
    expect(moved.title, 'Duruşma günü değişti');
    expect(moved.hearing, at(40).key);
    // The agenda opens on the new day, not on the one it was noticed.
    expect(
      moved.actions.singleWhere((a) => a.what == BriefingDo.openHearing).target,
      on(40).toIso8601String(),
    );
  });

  test(
    'all that reading puts aside is listed: closed cases, notifications',
    () {
      final records = [
        for (var i = 1; i <= 45; i++)
          kase('2024/$i', state: 'Kapalı (Takipsizlik)(20/12/2026)'),
      ];
      db.adoptUyapNotices([
        for (var i = 10; i < 20; i++)
          UyapNoticeRow(
            source: UyapNoticeSource.web,
            id: '$i',
            title: 'Tahsilat Bilgisi',
            body: '$civil nin 2025/1 Hukuk Dava Dosyası nda $i işlem yapıldı.',
            sentAt: DateTime(2026, 12, 23, 9, i),
            remoteRead: true,
          ),
      ]);
      final news = build([...records, kase('2025/1')]).news;
      final closed = news.singleWhere((i) => i.id == 'kapanan');
      expect(closed.lines, hasLength(45));
      expect(closed.dismiss, hasLength(45));
      final told = news.singleWhere((i) => i.notices.isNotEmpty);
      // The first is the text itself.
      expect(told.notices, hasLength(10));
      expect(told.lines, hasLength(9));
    },
  );

  test('a case opened again is not told as closed by its old record', () {
    final closed = kase('2025/1', state: 'Kapalı (Karar)(20/12/2026)');
    void status(String s, int day) => db.mergeCases([
      PortalCase(
        key: caseKey('2025/1', civil),
        number: '2025/1',
        court: civil,
        status: Observed(s, PortalChannel.uyapWeb, DateTime.utc(2026, 12, day)),
      ),
    ]);
    expect(build([closed]).news.single.id, 'kapanan');
    status('Kapalı', 21);
    expect(build([closed]).news.single.id, 'kapanan');
    status('Açık', 23);
    expect(build([closed]).news, isEmpty);
  });

  test('UYAP\'s notifications go by the lawyer\'s word, not UYAP\'s; one of '
      'a document told is not said twice', () {
    UyapNoticeRow row(String id, String title, {bool? local}) => UyapNoticeRow(
      source: UyapNoticeSource.web,
      id: id,
      title: title,
      body: '$civil nin 2025/1 Hukuk Dava Dosyası nda işlem yapıldı.',
      sentAt: DateTime(2026, 12, 23, 9, int.parse(id)),
      remoteRead: true,
      localRead: local,
      localReadAt: local == null ? null : now.toIso8601String(),
    );
    db.adoptUyapNotices([
      row('1', 'Tahsilat Bilgisi'),
      row('2', 'Gelen Evrak'),
      row('3', 'Reddiyat Bilgisi', local: true),
    ]);
    final b = build([
      kase(
        '2025/1',
        documents: [doc('a', 'Bilirkişi Raporu', '22/12/2026 10:00')],
        fresh: {'a'},
      ),
    ]);
    expect([
      for (final i in b.news) i.title,
    ], unorderedEquals(['Bilirkişi Raporu', 'Tahsilat Bilgisi']));
  });

  test('a deadline of a notice waits to be confirmed; the other side\'s is '
      'not shown', () {
    kase('2025/1');
    db.replaceNoticeDeadlines('n1', [
      record('a', 'olasiBizim'),
      record('b', 'olasiKarsi'),
    ]);
    var b = build([]);
    final item = b.groups.last.items.single;
    expect(item.title, 'Olası süre: İstinaf');
    expect(item.text, contains('31 Aralık Perşembe'));
    expect(item.text, contains('Tebliğ günü 17 Aralık'));
    expect(db.confirmDeadline('uets:n1:r:a', now: now), isTrue);
    b = build([]);
    final kept = b.groups.last.items.single;
    expect(kept.agenda?.kind, 'deadline');
    expect(kept.canFinish, isTrue);
  });

  test('not read for a day, it says so instead of "no news"', () {
    db.setMeta('hearings_at:uyapWeb', DateTime(2026, 12, 23, 8, 30).toString());
    final b = build([kase('2025/1')]);
    expect(b.stale, isTrue);
    expect(say(b), startsWith('UYAP en son dün 08:30 okundu.'));
  });

  test('nothing kept yet: how to begin', () {
    final empty = PortalDatabase.memory();
    addTearDown(empty.dispose);
    final b = buildBriefing(empty, records: const [], now: now);
    expect(say(b), startsWith('UYAP’a bağlandığınızda'));
    expect(b.news, isEmpty);
  });
}
