import 'dart:io';

import 'package:evrak_convert/models/evrak_file.dart';
import 'package:evrak_convert/services/portal/briefing.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/uyap/uyap_case_links.dart';
import 'package:evrak_convert/ui/desktop/briefing_board.dart';
import 'package:evrak_convert/ui/desktop/desktop_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late List<EvrakFile> recent;
  final now = DateTime(2026, 10, 7, 8, 50);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('folio_home_');
    recent = [
      for (final name in [
        'Cevap dilekçesi.udf',
        'Bilirkişi raporuna itiraz.udf',
        'Tarama 2026-10-06.pdf',
        'Vekaletname.docx',
      ])
        EvrakFile.fromPath(
          (File(p.join(dir.path, name))..writeAsStringSync('x')).path,
        ),
    ];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<List<String>> pump(
    WidgetTester tester,
    Size size, {
    DesktopHomeOffice office = const DesktopHomeOffice(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DesktopHome(
            name: 'Av. Deniz Kaya',
            recent: recent,
            office: office,
            links: UyapCaseLinks(directory: dir),
            now: () => now,
            onSearch: (q) => calls.add('search:$q'),
            onOpen: (f) => calls.add('open:${p.basename(f.path)}'),
            onEdit: (f) => calls.add('edit:${p.basename(f.path)}'),
            onSendUyap: (f) => calls.add('send:${p.basename(f.path)}'),
            onArchive: () => calls.add('archive'),
            onDrafts: () => calls.add('drafts'),
            onAgenda: () => calls.add('agenda'),
            onUets: () => calls.add('uets'),
            onDevices: () => calls.add('devices'),
            devices: const HomeDevices(
              status: 'Telefon ağda. Son eşitleme 08:40',
              ok: true,
            ),
            briefing: BriefingHandlers(
              onAction: (i, a) => calls.add('do:${i.id}:${a.what.name}'),
              onLine: (i, l) => calls.add('line:${i.id}:${l.document}'),
              onRead: (all) =>
                  calls.add('read:${all.map((i) => i.id).join(',')}'),
              onDone: (i) => calls.add('done:${i.id}'),
            ),
            onNewDocument: () => calls.add('new'),
            onOpenToEdit: () => calls.add('openToEdit'),
            onJoinLive: () => calls.add('liveJoin'),
            onShareLive: () => calls.add('liveShare'),
            onShareLiveFile: (f) => calls.add('live:${p.basename(f.path)}'),
          ),
        ),
      ),
    );
    await tester.pump();
    return calls;
  }

  final hearing = BriefingItem(
    id: 'durusma:1',
    when: '10:30',
    title: 'Duruşma, Ayşe Kara',
    line: '2025/412, Antalya 3. Asliye Hukuk',
    text: '4 Kasım tarihli zapt dosyada.',
    caseKey: 'k1',
    day: DateTime(2026, 10, 7, 10, 30),
    hearing: 'h1',
    actions: const [
      BriefingAction(BriefingDo.openCase, 'Dosyayı aç'),
      BriefingAction(BriefingDo.openHearing, 'Ajandada gör'),
    ],
  );
  final deadline = BriefingItem(
    id: 'ajanda:s',
    when: 'Bugün',
    tone: BriefingTone.urgent,
    title: 'İstinaf süresi',
    line: '2024/700, Antalya 5. Asliye Ticaret',
    day: DateTime(2026, 10, 7),
    agenda: AgendaItem(
      id: 's',
      kind: 'deadline',
      title: 'İstinaf süresi',
      at: DateTime(2026, 10, 7),
      updated: now,
    ),
    actions: const [BriefingAction(BriefingDo.openDay, 'Ajandada gör')],
  );
  BriefingItem news(int n, Set<String> came) => BriefingItem(
    id: 'evrak:$n',
    when: 'Dün',
    title: 'Gerekçeli Karar $n',
    line: '2025/$n, Antalya 7. Asliye Hukuk Mahkemesi ve uzun bir ad daha',
    place: '2025/$n, Antalya 7. Asliye Hukuk. Müvekkil Selma Koç (davacı)',
    linesTitle: 'Yeni evrak',
    lines: [BriefingLine('Gerekçeli Karar', caseKey: 'e$n', document: 'd$n')],
    read: {'d$n', ...came},
    caseKey: 'e$n',
    actions: const [
      BriefingAction(BriefingDo.openDocument, 'Evrakı aç', target: 'd'),
      BriefingAction(BriefingDo.openCase, 'Dosyayı aç'),
      BriefingAction(BriefingDo.askAi, 'Yapay zekâya sor'),
      BriefingAction(BriefingDo.addDeadline, 'Süre ekle'),
    ],
  );
  DesktopHomeOffice office({int count = 3, Set<String> came = const {}}) =>
      DesktopHomeOffice(
        unread: 2,
        briefing: Briefing(
          readAt: DateTime(2026, 10, 7, 8, 31),
          routine: 7,
          own: 2,
          sentence: const [
            BriefingPiece('Üç dosyanızda '),
            BriefingPiece('yenilik', item: 'evrak:1'),
            BriefingPiece(' var. Bugün '),
            BriefingPiece('bir duruşmanız', item: 'durusma:1'),
            BriefingPiece(' var.'),
          ],
          news: [for (var n = 1; n <= count; n++) news(n, came)],
          groups: [
            BriefingGroup('Bugün', [hearing, deadline]),
          ],
        ),
      );
  Finder item(String id) => find.byKey(ValueKey('briefing-item-$id'));
  Finder detail(String id) => find.byKey(ValueKey('briefing-detail-$id'));

  // The Fold open (the owner's own, both ways), tablets and iPads, less the
  // panel's icons and the system's bars.
  for (final size in const [
    Size(814, 757),
    Size(726, 845),
    Size(774, 880),
    Size(668, 1080),
    Size(724, 1230),
    Size(1057, 700),
    Size(1104, 776),
  ]) {
    testWidgets('a Fold or a tablet of $size sees the whole page, today with '
        'it', (tester) async {
      await pump(tester, size, office: office(count: 9));
      expect(tester.takeException(), isNull);
      final page = tester.state<ScrollableState>(find.byType(Scrollable).first);
      expect(page.position.maxScrollExtent, 0);
      for (final shown in [
        find.byKey(const ValueKey('home-portal-uets')),
        find.byKey(const ValueKey('home-devices')),
        find.byKey(const ValueKey('briefing-agenda')),
        item('durusma:1'),
        find.byKey(const ValueKey('home-recent-0')),
      ]) {
        final at = tester.getRect(shown);
        expect(at.top, greaterThanOrEqualTo(0));
        expect(at.bottom, lessThanOrEqualTo(size.height));
        expect(shown.hitTestable(), findsOne);
      }
    });
  }

  testWidgets('what is typed stays as a keyboard comes and goes', (
    tester,
  ) async {
    await pump(tester, const Size(1104, 900), office: office());
    await tester.enterText(find.byType(TextField), 'tanık');
    tester.view.viewInsets = const FakeViewPadding(bottom: 420);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('tanık'), findsOne);
    tester.view.resetViewInsets();
    await tester.pump();
    expect(find.text('tanık'), findsOne);
  });

  for (final size in const [
    Size(1900, 1000),
    Size(1200, 860),
    Size(1000, 700),
    Size(780, 640),
    // An unfolded phone, beside the panel's icons.
    Size(774, 880),
    Size(624, 800),
  ]) {
    testWidgets('the briefing fits ${size.width} px', (tester) async {
      await pump(tester, size, office: office(count: 40));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Günaydın, Av. Deniz Kaya'), findsOne);
      expect(find.textContaining('UYAP bugün 08:31 okundu'), findsOne);
      expect(find.text('UYAP Web'), findsOne);
      expect(find.text('UYAP Mobil'), findsOne);
      expect(find.text('UETS'), findsOne);
      expect(find.text('Cihazlarım'), findsOne);
      expect(find.text('Bağlı değil, 2 okunmamış'), findsOne);
      expect(find.text('Yeni gelenler'), findsOne);
      expect(detail('evrak:1'), findsOne);
    });
  }

  testWidgets('a row, the sentence and the arrows choose what is read; Enter '
      'does its first', (tester) async {
    final calls = await pump(tester, const Size(1500, 900), office: office());
    expect(detail('evrak:1'), findsOne);
    expect(
      find.text(
        'Ayrıca 7 tebliğ mazbatası ve makbuz, sizin gönderdiğiniz 2 evrak '
        'geldi.',
      ),
      findsOne,
    );
    await tester.tap(item('durusma:1'));
    await tester.pump();
    expect(detail('durusma:1'), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(detail('evrak:3'), findsOne);
    for (var n = 0; n < 2; n++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(detail('ajanda:s'), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(calls, ['do:ajanda:s:openDay']);
    calls.clear();
    await tester.tap(item('evrak:2'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('briefing-line-d2')));
    await tester.tap(find.byKey(const ValueKey('briefing-do-addDeadline')));
    expect(calls, ['line:evrak:2:d2', 'do:evrak:2:addDeadline']);
  });

  testWidgets('in a narrow window the news leave room for today', (
    tester,
  ) async {
    await pump(tester, const Size(1000, 900), office: office(count: 9));
    expect(item('evrak:4'), findsOne);
    expect(item('evrak:5'), findsNothing);
    expect(item('durusma:1'), findsOne);
    await tester.ensureVisible(
      find.byKey(const ValueKey('briefing-news-more')),
    );
    await tester.pump();
    await tester.tap(find.text('5 yenilik daha'));
    await tester.pump();
    expect(item('evrak:9'), findsOne);
  });

  testWidgets('read or done, it goes at once and the next is read', (
    tester,
  ) async {
    final calls = await pump(tester, const Size(1500, 900), office: office());
    await tester.tap(item('evrak:2'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('briefing-read')));
    await tester.pump();
    expect(calls, ['read:evrak:2']);
    expect(item('evrak:2'), findsNothing);
    expect(detail('evrak:3'), findsOne);
    calls.clear();
    await tester.tap(item('ajanda:s'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('briefing-done')));
    await tester.pump();
    expect(calls, ['done:ajanda:s']);
    expect(detail('durusma:1'), findsOne);
    calls.clear();
    await tester.tap(find.byKey(const ValueKey('briefing-news-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('briefing-read-all')));
    await tester.pumpAndSettle();
    expect(calls, ['read:evrak:1,evrak:3']);
    expect(
      find.text('Son bir haftada yeni evrak ya da bildirim yok.'),
      findsOne,
    );
  });

  testWidgets('read, it comes back with a document that came since', (
    tester,
  ) async {
    const size = Size(1500, 900);
    await pump(tester, size, office: office());
    await tester.tap(item('evrak:2'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('briefing-read')));
    await tester.pump();
    // Gathered again before it is written: still aside.
    await pump(tester, size, office: office());
    expect(item('evrak:2'), findsNothing);
    await pump(tester, size, office: office(came: {'yeni'}));
    expect(item('evrak:2'), findsOne);
  });

  testWidgets('not gathered yet, nothing is said to be empty', (tester) async {
    await pump(
      tester,
      const Size(1500, 900),
      office: const DesktopHomeOffice(loaded: false),
    );
    expect(find.byType(CircularProgressIndicator), findsOne);
    expect(find.textContaining('yok'), findsNothing);
  });

  testWidgets('never read, it says how the news come', (tester) async {
    final calls = await pump(tester, const Size(1500, 900));
    expect(find.textContaining('UYAP henüz okunmadı'), findsOne);
    await tester.tap(find.byKey(const ValueKey('home-devices-action')));
    expect(calls, ['devices']);
  });

  testWidgets('the header\'s Editör opens the document left off in this '
      'window\'s editor; its arrow lists a new one, the computer\'s and the '
      'others', (tester) async {
    final calls = await pump(tester, const Size(1440, 900));
    await tester.tap(find.byKey(const ValueKey('home-editor')));
    expect(calls, ['edit:${p.basename(recent.first.path)}']);
    calls.clear();
    await tester.tap(find.byKey(const ValueKey('home-editor-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Kaldığım yerden'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-editor-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-editor-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-editor-open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-editor-menu')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey('home-editor-recent-${recent[1].path}')),
    );
    await tester.pumpAndSettle();
    expect(calls, ['new', 'openToEdit', 'edit:${p.basename(recent[1].path)}']);
  });

  testWidgets('searches, and goes back to the documents left off', (
    tester,
  ) async {
    final calls = await pump(tester, const Size(1440, 900));
    await tester.enterText(find.byKey(const ValueKey('home-search')), 'kira');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.tap(find.byKey(const ValueKey('home-archive')));
    await tester.tap(find.byKey(const ValueKey('home-recent-0')));
    // A PDF is not edited here: it is shown.
    await tester.tap(find.byKey(const ValueKey('home-recent-2')));
    expect(calls, [
      'search:kira',
      'archive',
      'edit:Cevap dilekçesi.udf',
      'open:Tarama 2026-10-06.pdf',
    ]);
    calls.clear();
    await tester.tap(find.byKey(const ValueKey('home-recent-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-recent-send')));
    await tester.pumpAndSettle();
    expect(calls, ['send:Cevap dilekçesi.udf']);
    expect(find.byKey(const ValueKey('home-recent-3')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
