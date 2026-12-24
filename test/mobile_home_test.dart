import 'package:evrak_convert/services/portal/briefing.dart';
import 'package:evrak_convert/ui/desktop/briefing_board.dart';
import 'package:evrak_convert/ui/desktop/desktop_home.dart';
import 'package:evrak_convert/ui/mobile/document_home.dart';
import 'package:evrak_convert/ui/mobile/mobile_briefing.dart';
import 'package:evrak_convert/ui/mobile/mobile_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final size in const [Size(360, 760), Size(390, 844)]) {
    testWidgets('the first page and the menu fit a ${size.width} px phone', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            drawer: MobileDrawer(
              group: 'agenda',
              home: true,
              agendaToday: 2,
              uetsUnread: 3,
              uyapCases: 12,
              onHome: () {},
              onGroup: opened.add,
              onFolders: () {},
              onSettings: () {},
              onConnectMobile: () {},
              onConnectWeb: () {},
              onConnectUets: () {},
              onSyncComputer: () {},
            ),
            body: Builder(
              builder: (context) => MobileDocumentHome(
                recent: const [],
                onOpen: () {},
                onNew: () {},
                onArchive: () {},
                onGallery: () {},
                onScan: () {},
                onLive: () => opened.add('live'),
                onRecovery: () {},
                onRecent: (_) {},
                onShare: (_) {},
                recoveryCount: 0,
                name: 'Av. Deniz Yılmaz',
                agendaToday: 2,
                deadlinesToday: 1,
                uetsUnread: 3,
                uyapCases: 12,
                uyapFresh: 4,
                onAgenda: () => opened.add('agenda'),
                onUets: () {},
                onUyap: () {},
                now: () => DateTime(2026, 10, 6, 9),
              ),
            ),
          ),
        ),
      );
      expect(find.text('6 Ekim Salı'), findsOne);
      expect(find.text('Günaydın, Av. Deniz Yılmaz'), findsOne);
      expect(find.text('Bugün 2 duruşma · 1 süre dolacak'), findsOne);
      expect(find.text('3 okunmamış tebligat'), findsOne);
      expect(find.text('12 dosya · 4 yeni evrak'), findsOne);
      final agenda = find.byKey(const ValueKey('mobile-agenda'));
      await tester.ensureVisible(agenda);
      await tester.pump();
      await tester.tap(agenda);
      expect(opened, ['agenda']);
      tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
      await tester.pumpAndSettle();
      expect(find.text('Bugün 2'), findsOne);
      // Further down the menu, past the office's pages.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('drawer-sync')),
        120,
        scrollable: find
            .descendant(
              of: find.byType(Drawer),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(const ValueKey('drawer-sync')), findsOne);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('drawer-uets')),
        -120,
        scrollable: find
            .descendant(
              of: find.byType(Drawer),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const ValueKey('drawer-uets')));
      expect(opened.last, 'uets');
    });
  }
  BriefingItem news(int n) => BriefingItem(
    id: 'evrak:$n',
    when: 'Dün',
    title: 'Gerekçeli Karar $n',
    line: '2025/$n, Antalya 7. Asliye Hukuk Mahkemesi ve uzun bir ad daha',
    place: '2025/$n, Antalya 7. Asliye Hukuk. Müvekkil Selma Koç (davacı)',
    linesTitle: 'Yeni evrak',
    lines: [BriefingLine('Karar $n', caseKey: 'e$n', document: 'd$n')],
    read: {'d$n'},
    caseKey: 'e$n',
    day: DateTime(2026, 10, 5),
    actions: const [
      BriefingAction(BriefingDo.openDocument, 'Evrakı aç', target: 'd'),
      BriefingAction(BriefingDo.openCase, 'Dosyayı aç'),
      BriefingAction(BriefingDo.addDeadline, 'Süre ekle'),
    ],
  );
  final hearing = BriefingItem(
    id: 'durusma:1',
    when: '10:30',
    title: 'Duruşma, Ayşe Kara',
    line: '2025/412, Antalya 3. Asliye Hukuk',
    text: '4 Kasım tarihli zapt dosyada.',
    caseKey: 'k1',
    day: DateTime(2026, 10, 6, 10, 30),
    hearing: 'h1',
    actions: const [BriefingAction(BriefingDo.openHearing, 'Ajandada gör')],
  );

  Future<List<String>> briefing(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    int count = 2,
    int later = 0,
    int tomorrow = 0,
    bool loaded = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileDocumentHome(
            recent: const [],
            onOpen: () {},
            onNew: () {},
            onArchive: () {},
            onGallery: () {},
            onRecovery: () {},
            onRecent: (_) {},
            onShare: (_) {},
            recoveryCount: 0,
            name: 'Av. Deniz Yılmaz',
            now: () => DateTime(2026, 10, 6, 9),
            briefing: MobileBriefing(
              office: DesktopHomeOffice(
                loaded: loaded,
                briefing: Briefing(
                  sentence: [
                    const BriefingPiece('Dosyalarınızda '),
                    if (count > 0) BriefingPiece('yenilik', item: 'evrak:1'),
                    const BriefingPiece(' var.'),
                  ],
                  news: [for (var n = 1; n <= count; n++) news(n)],
                  groups: [
                    BriefingGroup('Bugün', [hearing]),
                    if (tomorrow > 0)
                      BriefingGroup('Yarın', [
                        for (var n = 41; n < 41 + tomorrow; n++) news(n),
                      ]),
                    BriefingGroup('Önümüzdeki günler', [
                      for (var n = 21; n < 21 + later; n++) news(n),
                    ], later: true),
                  ],
                  readAt: DateTime(2026, 10, 6, 8, 5),
                ),
              ),
              now: () => DateTime(2026, 10, 6, 9),
              devices: const HomeDevices(
                status: 'Büro bilgisayarı ağda. Son eşitleme 08:40',
                ok: true,
              ),
              onDevices: () => calls.add('devices'),
              onAgenda: () => calls.add('agenda'),
              handlers: BriefingHandlers(
                onAction: (i, a) => calls.add('do:${i.id}:${a.what.name}'),
                onLine: (i, l) => calls.add('line:${i.id}:${l.document}'),
                onRead: (all) =>
                    calls.add('read:${all.map((i) => i.id).join(',')}'),
                onDone: (i) => calls.add('done:${i.id}'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return calls;
  }

  for (final width in const [320.0, 360.0, 390.0]) {
    testWidgets('the briefing stands on a $width px phone; the one tapped is '
        'read in a sheet that goes before what is asked in it', (tester) async {
      final calls = await briefing(tester, size: Size(width, 780));
      expect(find.text('UYAP bugün 08:05 okundu'), findsOne);
      expect(find.text('Büro bilgisayarı ağda. Son eşitleme 08:40'), findsOne);
      await tester.tap(find.byKey(const ValueKey('mobile-devices')));
      expect(calls, ['devices']);

      final row = find.byKey(const ValueKey('briefing-item-evrak:1'));
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('briefing-detail-evrak:1'));
      expect(sheet, findsOne);
      expect(find.text('Karar 1'), findsOne);
      await tester.tap(find.byKey(const ValueKey('briefing-do-openDocument')));
      await tester.pumpAndSettle();
      expect(calls.last, 'do:evrak:1:openDocument');
      expect(sheet, findsNothing);

      // A document's own line opens that document.
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('briefing-line-d1')));
      await tester.pumpAndSettle();
      expect(calls.last, 'line:evrak:1:d1');
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('what is marked read leaves the phone page at once', (
    tester,
  ) async {
    final calls = await briefing(tester);
    final row = find.byKey(const ValueKey('briefing-item-evrak:1'));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('briefing-read')));
    await tester.pumpAndSettle();
    expect(calls, ['read:evrak:1']);
    expect(row, findsNothing);
    expect(find.byKey(const ValueKey('briefing-item-evrak:2')), findsOne);
  });

  testWidgets('a phone unfolded with the sheet open: its buttons still work', (
    tester,
  ) async {
    final calls = <String>[];
    final wide = ValueNotifier(false);
    addTearDown(wide.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: wide,
            builder: (_, open, _) => open
                ? const SizedBox()
                : SingleChildScrollView(
                    child: MobileBriefing(
                      office: DesktopHomeOffice(
                        briefing: Briefing(news: [news(1)]),
                      ),
                      handlers: BriefingHandlers(
                        onAction: (_, a) => calls.add(a.what.name),
                        onLine: (_, l) => calls.add('line:${l.document}'),
                        onRead: (_) => calls.add('read'),
                        onDone: (_) => calls.add('done'),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
    for (final (button, call) in [
      ('briefing-do-openDocument', 'openDocument'),
      ('briefing-line-d1', 'line:d1'),
      ('briefing-read', 'read'),
    ]) {
      wide.value = false;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('briefing-item-evrak:1')));
      await tester.pumpAndSettle();
      wide.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(MobileBriefing), findsNothing);
      await tester.tap(find.byKey(ValueKey(button)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(calls.last, call);
      expect(find.byType(BottomSheet), findsNothing);
    }
  });

  testWidgets('a word of the sentence opens what it names', (tester) async {
    await briefing(tester);
    await tester.tapOnText(find.textRange.ofSubstring('yenilik').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('briefing-detail-evrak:1')), findsOne);
  });

  testWidgets('many news stand behind a button, for today to be seen', (
    tester,
  ) async {
    await briefing(tester, count: 12);
    expect(find.byKey(const ValueKey('briefing-item-evrak:4')), findsOne);
    expect(find.byKey(const ValueKey('briefing-item-evrak:5')), findsNothing);
    final more = find.byKey(const ValueKey('briefing-news-more'));
    await tester.ensureVisible(more);
    await tester.pump();
    await tester.tap(more);
    await tester.pump();
    expect(find.byKey(const ValueKey('briefing-item-evrak:12')), findsOne);
  });

  // Tomorrow is told whole; with nothing in it, it is not there at all.
  for (final tomorrow in const [0, 7]) {
    testWidgets('the days after tomorrow show their first few, with $tomorrow '
        'tomorrow', (tester) async {
      await briefing(
        tester,
        later: 7,
        tomorrow: tomorrow,
        size: const Size(390, 2600),
      );
      if (tomorrow > 0) {
        expect(find.byKey(const ValueKey('briefing-item-evrak:47')), findsOne);
      }
      expect(find.byKey(const ValueKey('briefing-item-evrak:24')), findsOne);
      expect(
        find.byKey(const ValueKey('briefing-item-evrak:25')),
        findsNothing,
      );
      final more = find.byKey(const ValueKey('briefing-days-more'));
      await tester.ensureVisible(more);
      await tester.pump();
      await tester.tap(more);
      await tester.pump();
      expect(find.byKey(const ValueKey('briefing-item-evrak:27')), findsOne);
    });
  }

  testWidgets('nothing is said to be empty before it was looked at', (
    tester,
  ) async {
    await briefing(tester, loaded: false);
    expect(find.text('Dosyalarınıza bakılıyor…'), findsOne);
    expect(find.text('Yeni gelenler'), findsNothing);
  });
}
