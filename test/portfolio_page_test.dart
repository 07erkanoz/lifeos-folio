import 'dart:convert';
import 'dart:io';

import 'package:evrak_convert/services/portal/observed.dart';
import 'package:evrak_convert/services/portal/portal_case.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/uyap/uyap_case_links.dart';
import 'package:evrak_convert/services/uyap/uyap_case_panel_controller.dart';
import 'package:evrak_convert/services/uyap/uyap_case_store.dart';
import 'package:evrak_convert/services/uyap/uyap_mobile_api.dart';
import 'package:evrak_convert/services/uyap/uyap_web_service.dart';
import 'package:evrak_convert/ui/portfolio/case_detail_page.dart';
import 'package:evrak_convert/ui/portfolio/portfolio_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/services/uyap/adalet_eimza.dart';
import 'package:evrak_convert/ui/widgets/uyap_connect_view.dart';

void main() {
  late Directory root;
  late PortalDatabase db;
  late UyapCaseStore store;
  late UyapCaseLinks links;
  const civil = 'Antalya 3. Asliye Hukuk Mahkemesi';
  const criminal = 'Manavgat 1. Ağır Ceza Mahkemesi';
  const enforcement = 'Antalya 5. İcra Dairesi';
  final asked = DateTime.utc(2026, 10, 6);

  PortalCase kase(String number, String court, String code, String status) =>
      PortalCase(
        key: caseKey(number, court),
        number: number,
        court: court,
        status: Observed(status, PortalChannel.uyapMobile, asked),
        details: Observed(
          {'yargiTuru': code, 'tur': 'Dava Dosyası', 'acilis': '12.03.2024'},
          PortalChannel.uyapMobile,
          asked,
          complete: false,
        ),
      );

  UyapCaseDocument doc(String key, String type, String day) => UyapCaseDocument(
    key: key,
    documentId: key,
    caseId: '1',
    type: type,
    number: key,
    approved: '$day 10:00',
    sender: 'Mahkeme',
    description: '',
  );

  setUp(() async {
    root = Directory.systemTemp.createTempSync('folio_portfolio_');
    store = UyapCaseStore(
      directory: Directory('${root.path}/destek'),
      settings: UyapSettings(
        directory: Directory('${root.path}/destek'),
        home: '${root.path}/ev',
      ),
    );
    links = UyapCaseLinks(directory: Directory('${root.path}/destek'));
    db = PortalDatabase.memory();
    // The first reading: nothing in it is news.
    db.mergeCases(
      [
        kase('2024/318', civil, '1', 'Açık'),
        kase('2025/9184', enforcement, '2', 'Kapalı'),
      ],
      portfolio: true,
      baseline: true,
    );
    // A case the next reading brought.
    db.mergeCases([kase('2026/295', criminal, '0', 'Açık')], portfolio: true);
    const target = UyapCase('1', '2024/318', '', civil);
    const parties = [
      UyapParty('AYŞE KARACA', 'Davacı', 'Av. Deniz Kaya', 'Kişi'),
      UyapParty('B. İNŞAAT LTD. ŞTİ.', 'Davalı', 'Av. Murat Er', 'Kurum'),
    ];
    await store.keep(
      target: target,
      details: const UyapCaseDetails(),
      parties: parties,
      documents: UyapCaseDocuments([doc('a', 'Tensip Zaptı', '01.09.2026')]),
    );
    await store.keep(
      target: target,
      details: const UyapCaseDetails(),
      parties: parties,
      documents: UyapCaseDocuments([
        doc('a', 'Tensip Zaptı', '01.09.2026'),
        doc('b', 'Bilirkişi Raporu', '06.10.2026'),
      ]),
    );
  });

  tearDown(() {
    db.dispose();
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// Lets the page's reading of files and the database finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<List<String>> pumpList(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shown = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PortfolioPage(
            database: db,
            store: store,
            lawyer: 'Av. Deniz Kaya',
            onShowCase: shown.add,
          ),
        ),
      ),
    );
    await settle(tester);
    return shown;
  }

  testWidgets('the portfolio lists the open cases with what is new', (
    tester,
  ) async {
    final shown = await pumpList(tester, const Size(1440, 900));
    expect(tester.takeException(), isNull);
    expect(find.text('2024/318'), findsOneWidget);
    expect(find.text('2026/295'), findsOneWidget);
    // Closed cases wait under their filter.
    expect(find.text('2025/9184'), findsNothing);
    expect(find.text('1 yeni evrak'), findsOneWidget);
    expect(find.text('Yeni dosya'), findsOneWidget);
    expect(find.textContaining('Yeni: Bilirkişi Raporu'), findsOneWidget);
    expect(find.text('MÜVEKKİL'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('portfolio-closed')));
    await tester.pump();
    expect(find.text('2025/9184'), findsOneWidget);
    expect(find.text('2024/318'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('portfolio-open')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('portfolio-search')),
      'karaca',
    );
    await tester.pump();
    expect(find.text('2024/318'), findsOneWidget);
    expect(find.text('2026/295'), findsNothing);
    await tester.tap(find.text('2024/318'));
    expect(shown, [caseKey('2024/318', civil)]);
  });

  testWidgets('the channels’ chips are buttons, on a desktop and a phone', (
    tester,
  ) async {
    await pumpList(tester, const Size(1440, 900));
    for (final key in const [
      'portfolio-connect-mobile',
      'portfolio-connect-web',
    ]) {
      final chip = find.byKey(ValueKey(key));
      expect(chip, findsOneWidget, reason: key);
      expect(tester.widget<InkWell>(chip).onTap, isNotNull);
    }
    // On a phone they are under the bar's one dot.
    await pumpList(tester, const Size(390, 844));
    await tester.tap(find.byKey(const ValueKey('portfolio-live')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('portfolio-connect-mobile')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('portfolio-connect-web')), findsOneWidget);
  });

  testWidgets('on a phone a filter is a list from below, several at once, '
      'and a search says where it found what', (tester) async {
    await pumpList(tester, const Size(390, 844));
    expect(find.text('2024/318'), findsOneWidget);
    expect(find.text('2026/295'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('portfolio-kind')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('portfolio-kind')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('portfolio-pick-Ceza')));
    await tester.pump();
    expect(find.text('1 dosyayı göster'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('portfolio-pick-Hukuk')));
    await tester.pump();
    expect(find.text('2 dosyayı göster'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('portfolio-pick-Hukuk')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('portfolio-pick-apply')));
    await tester.pumpAndSettle();
    expect(find.text('2026/295'), findsOneWidget);
    expect(find.text('2024/318'), findsNothing);
    // The chip says what was chosen; Temizle takes it off.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('portfolio-kind')),
        matching: find.text('Ceza'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('portfolio-clear')));
    await tester.pump();
    expect(find.text('2024/318'), findsOneWidget);
    // Searched: how many in each field, and the closed ones beside.
    await tester.enterText(
      find.byKey(const ValueKey('portfolio-search')),
      'karaca',
    );
    await tester.pump();
    expect(find.text('2024/318'), findsOneWidget);
    expect(find.text('2026/295'), findsNothing);
    final party = find.byKey(const ValueKey('portfolio-scope-party'));
    expect(
      find.descendant(of: party, matching: find.text('1')),
      findsOneWidget,
    );
    final number = find.byKey(const ValueKey('portfolio-scope-number'));
    expect(
      find.descendant(of: number, matching: find.text('0')),
      findsOneWidget,
    );
    await tester.tap(number);
    await tester.pump();
    expect(find.text('2024/318'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the portfolio fits a phone', (tester) async {
    await pumpList(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
    expect(find.text('2024/318'), findsOneWidget);
  });

  testWidgets('a case page marks its new documents and takes them off the '
      'new ones', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = UyapCasePanelController(
      web: UyapWebService.forTesting(),
      mobile: UyapMobileApi.forTesting(Uri.parse('http://127.0.0.1:9/')),
      store: store,
      links: links,
      pause: Duration.zero,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CaseDetailPage(
            caseKey: caseKey('2024/318', civil),
            database: db,
            controller: controller,
            links: links,
            lawyer: 'Av. Deniz Kaya',
            onBack: () {},
            onOpen: (_) {},
          ),
        ),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('case-number')), findsOneWidget);
    expect(find.text('YENİ'), findsOneWidget);
    // The window has room: the parties named in the heading, the cards'
    // room given to the documents.
    expect(find.byKey(const ValueKey('case-parties-strip')), findsOneWidget);
    expect(find.text('BİZİM TARAF · 1'), findsNothing);
    // Seen: the list no longer counts it new.
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    final kept = await tester.runAsync(() => store.load(civil, '2024/318'));
    expect(kept!.fresh, isEmpty);
    expect(db.caseStates()[caseKey('2024/318', civil)]!.fresh, 0);
    await tester.tap(find.byKey(const ValueKey('case-tab-facts')));
    await tester.pump();
    expect(find.text('Mahkeme'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> pumpCase(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = UyapCasePanelController(
      web: UyapWebService.forTesting(),
      mobile: UyapMobileApi.forTesting(Uri.parse('http://127.0.0.1:9/')),
      store: store,
      links: links,
      pause: Duration.zero,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CaseDetailPage(
            caseKey: caseKey('2024/318', civil),
            database: db,
            controller: controller,
            links: links,
            lawyer: 'Av. Deniz Kaya',
            onBack: () {},
            onOpen: (_) {},
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('a court case\'s fees, advances and payments out have a tab of '
      'their own, opened from the tile in its heading', (tester) async {
    await tester.runAsync(
      () => store.keep(
        target: const UyapCase('1', '2024/318', '', civil),
        details: const UyapCaseDetails(),
        parties: const [],
        documents: UyapCaseDocuments([
          doc('a', 'Tensip Zaptı', '01.09.2026'),
          doc('b', 'Bilirkişi Raporu', '06.10.2026'),
        ]),
        money: const UyapCaseMoney(
          collected: 2200,
          fees: [
            UyapMoneyItem(
              kind: 'Başvurma Harcı',
              date: '12.03.2024 10:41',
              amount: 427.6,
              receipt: '2024-1',
            ),
            UyapMoneyItem(
              kind: 'Peşin Harç',
              date: '12.03.2024 10:41',
              amount: 3415.5,
            ),
          ],
          collections: [
            UyapMoneyItem(
              kind: 'Gider Avansı',
              date: '12.03.2024 10:41',
              amount: 2200,
            ),
          ],
        ),
      ),
    );
    await pumpCase(tester, const Size(1440, 900));
    expect(tester.takeException(), isNull);
    expect(find.text('3.843,10 TL'), findsOneWidget, reason: 'the tile');
    await tester.tap(find.byKey(const ValueKey('case-fact-money')));
    await tester.pump();
    expect(find.text('HARÇLAR · 2'), findsOneWidget);
    expect(find.text('Başvurma Harcı'), findsOneWidget);
    expect(find.text('12.03.2024 · Makbuz 2024-1'), findsOneWidget);
    expect(find.text('TAHSİLATLAR · 1'), findsOneWidget);
    expect(find.text('Gider Avansı'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a case not yet read from UYAP Web says where its fees come '
      'from', (tester) async {
    await pumpCase(tester, const Size(1440, 900));
    expect(find.byKey(const ValueKey('case-fact-money')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('case-tab-money')));
    await tester.pump();
    expect(find.textContaining('UYAP Web’den gelir'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('documents are chosen together on the list, to be downloaded '
      'through UYAP\'s door', (tester) async {
    final check = AdaletEimza.check;
    AdaletEimza.check = () async => false;
    addTearDown(() => AdaletEimza.check = check);
    UyapDoorMemory.reset();
    await pumpCase(tester, const Size(1440, 900));
    await tester.tap(find.byKey(const ValueKey('case-doc-select')));
    await tester.pump();
    expect(find.byKey(const ValueKey('case-doc-pick-bar')), findsOneWidget);
    expect(find.text('Evrak seçin'), findsOneWidget);
    // No office here: giving a task is not offered.
    expect(find.byKey(const ValueKey('case-doc-pick-task')), findsNothing);
    // A row's tap chooses it rather than opening it.
    await tester.tap(find.byKey(const ValueKey('case-doc-b')));
    await tester.pump();
    expect(find.text('1 evrak seçili'), findsOneWidget);
    expect(find.byKey(const ValueKey('case-preview-title')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('case-doc-pick-download')));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('UYAP’a bağlan'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Kapat'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const ValueKey('case-doc-pick-done')));
    await tester.pump();
    expect(find.byKey(const ValueKey('case-doc-pick-bar')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a document is shown beside the list, which keeps its place; '
      'the arrows go through it and the preview folds away', (tester) async {
    // The door asks whether Adalet E-İmza is here; not this test's machine.
    final check = AdaletEimza.check;
    AdaletEimza.check = () async => false;
    addTearDown(() => AdaletEimza.check = check);
    UyapDoorMemory.reset();
    await pumpCase(tester, const Size(1440, 900));
    expect(tester.takeException(), isNull);
    // Closed until a document is chosen: the list has the width.
    expect(find.byKey(const ValueKey('case-preview-show')), findsOneWidget);
    expect(find.byKey(const ValueKey('case-preview-title')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('case-doc-b')));
    await tester.pump();
    final title = find.byKey(const ValueKey('case-preview-title'));
    expect(tester.widget<Text>(title).data, 'Bilirkişi Raporu');
    // Not on this computer: a click opens UYAP's one door; closed, the
    // document stays to be fetched, and the arrows do not ask for the
    // others.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('UYAP’a bağlan'), findsOneWidget);
    // On a computer the card and the web portal are offered first.
    expect(find.text('Adalet E-İmza ile'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Kapat'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('UYAP’a bağlan'), findsNothing);
    expect(find.text('Bu evrak henüz indirilmedi'), findsOneWidget);
    expect(find.byKey(const ValueKey('case-preview-fetch')), findsOneWidget);
    expect(find.byKey(const ValueKey('case-doc-list')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(tester.widget<Text>(title).data, 'Tensip Zaptı');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(tester.widget<Text>(title).data, 'Bilirkişi Raporu');
    await tester.tap(find.byKey(const ValueKey('case-preview-close')));
    await tester.pump();
    expect(title, findsNothing);
    expect(find.byKey(const ValueKey('case-preview-show')), findsOneWidget);
    // Choosing a document opens it again; Esc closes it.
    await tester.tap(find.byKey(const ValueKey('case-doc-a')));
    await tester.pump();
    expect(tester.widget<Text>(title).data, 'Tensip Zaptı');
    // Esc (and the back button) close it first; with it closed they leave
    // the page.
    expect(CaseDetailPage.closePreview(), isTrue);
    await tester.pump();
    expect(title, findsNothing);
    expect(CaseDetailPage.closePreview(), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a wide case page names its sides and its kind in the heading', (
    tester,
  ) async {
    await pumpCase(tester, const Size(1440, 900));
    final strip = find.byKey(const ValueKey('case-parties-strip'));
    expect(strip, findsOneWidget);
    expect(
      find.descendant(of: strip, matching: find.text('MÜVEKKİL')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: strip, matching: find.textContaining('Karaca')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: strip, matching: find.textContaining('Murat Er')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a low window starts the heading in its line, the list given '
      'the room', (tester) async {
    await pumpCase(tester, const Size(1366, 680));
    expect(find.byKey(const ValueKey('case-header-folded')), findsOneWidget);
    expect(find.byKey(const ValueKey('case-doc-b')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('case-header-details')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('case-header-folded')), findsNothing);
    expect(find.byKey(const ValueKey('case-parties-strip')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('case-header-fold')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('case-header-folded')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on a phone the sides are named in the heading and the '
      'documents start on the first screen', (tester) async {
    await pumpCase(tester, const Size(390, 844));
    expect(find.byKey(const ValueKey('case-parties-strip')), findsOneWidget);
    expect(find.text('BİZİM TARAF · 1'), findsNothing);
    final tabs = find.byKey(const ValueKey('case-tab-documents'));
    // Two cards for the sides and two rows of boxes kept them past 900.
    expect(tester.getTopLeft(tabs).dy, lessThan(700));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on a phone a document opens on a page of its own, the next '
      'one beside it', (tester) async {
    await pumpCase(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('case-doc-b')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('case-doc-b')));
    await tester.pumpAndSettle();
    expect(find.text('Bu evrak henüz indirilmedi'), findsOneWidget);
    expect(find.textContaining('1 / 2'), findsOneWidget);
    // The document has the screen; the bar below is its own height.
    expect(tester.getSize(find.byType(PageView)).height, greaterThan(600));
    expect(find.text('Tensip Zaptı'), findsOneWidget);
    await tester.tap(find.text('Tensip Zaptı'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 / 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // The list where it was left.
    expect(find.byKey(const ValueKey('case-doc-b')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on a phone a kept document goes full screen, and back out', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final record = await store.keep(
        target: const UyapCase('1', '2024/318', '', civil),
        details: const UyapCaseDetails(),
        parties: const [],
        documents: UyapCaseDocuments([
          doc('a', 'Tensip Zaptı', '01.09.2026'),
          doc('b', 'Bilirkişi Raporu', '06.10.2026'),
        ]),
      );
      await store.save(
        record,
        doc('b', 'Bilirkişi Raporu', '06.10.2026'),
        Uint8List.fromList(utf8.encode('rapor')),
      );
    });
    await pumpCase(tester, const Size(390, 844));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('case-doc-b')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('case-doc-b')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('case-doc-b')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('case-preview-full')));
    await tester.pumpAndSettle();
    // The document alone: no bar above it, none below.
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Tensip Zaptı'), findsNothing);
    // Back leaves full screen, not the document.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.textContaining('1 / 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
