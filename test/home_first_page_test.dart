import 'dart:io';
import 'dart:ui';

import 'package:evrak_convert/main.dart';
import 'package:evrak_convert/services/search/library_controller.dart';
import 'package:evrak_convert/ui/desktop/desktop_home.dart';
import 'package:evrak_convert/ui/home_page.dart';
import 'package:evrak_convert/ui/mobile/document_home.dart';
import 'package:evrak_convert/ui/mobile/mobile_briefing.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A phone that unfolds: its first page on the cover screen and on the
/// wide one, and the way back to it.
void main() {
  const cover = Size(390, 844), open = Size(850, 944);

  Future<HomePageState> start(WidgetTester tester, Size size) async {
    HomePage.handheldForTest = true;
    addTearDown(() => HomePage.handheldForTest = false);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('folio_first_page_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final library = LibraryController(
      databasePath: ':memory:',
      watchFolders: false,
    );
    final appearance = ThemeController(settingsPath: '${dir.path}/theme.json');
    await tester.runAsync(library.initialize);
    addTearDown(library.dispose);
    addTearDown(appearance.dispose);
    await tester.pumpWidget(
      EvrakConvertApp(library: library, appearance: appearance),
    );
    await tester.pump(const Duration(milliseconds: 400));
    return tester.state<HomePageState>(find.byType(HomePage));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('unfolded, it opens on the briefing; folded and unfolded, it '
      'stays there', (tester) async {
    await start(tester, open);
    expect(find.byType(DesktopHome), findsOne);
    expect(find.byKey(const ValueKey('nav-home')), findsOne);

    tester.view.physicalSize = cover;
    await settle(tester);
    expect(find.byType(MobileDocumentHome), findsOne);
    expect(find.byType(MobileBriefing), findsOne);
    tester.view.physicalSize = open;
    await settle(tester);
    expect(find.byType(DesktopHome), findsOne);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size, wide) in const [
    ('Fold, open', Size(850, 944), true),
    ('Fold, open and turned', Size(944, 850), true),
    ('Fold, its cover', Size(360, 880), false),
    ('Android tablet', Size(800, 1280), true),
    ('Android tablet, turned', Size(1280, 800), true),
    ('small tablet', Size(600, 960), false),
    ('iPad mini', Size(744, 1133), true),
    ('iPad mini, turned', Size(1133, 744), true),
    ('iPad', Size(820, 1180), true),
    ('iPad Pro', Size(1032, 1376), true),
    ('iPad Pro, turned', Size(1376, 1032), true),
    ('iPad, half of it', Size(678, 1024), false),
    ('iPad, a third of it', Size(375, 1024), false),
  ]) {
    for (final type in const [1.0, 1.4]) {
      testWidgets('$name opens on the briefing, type x$type', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = type;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await start(tester, size);
        await settle(tester);
        expect(tester.takeException(), isNull);
        final desk = find.byType(DesktopHome);
        final phone = find.byType(MobileBriefing);
        if (type == 1) {
          expect(desk, wide ? findsOne : findsNothing);
          expect(phone, wide ? findsNothing : findsOne);
        } else {
          expect(desk.evaluate().length + phone.evaluate().length, 1);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('a Fold held half open like a book has the briefing on the '
      'far side of its hinge', (tester) async {
    addTearDown(tester.view.resetDisplayFeatures);
    tester.view.displayFeatures = const [
      DisplayFeature(
        bounds: Rect.fromLTWH(425, 0, 0, 944),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureHalfOpened,
      ),
    ];
    final home = await start(tester, open);
    await settle(tester);
    expect(tester.takeException(), isNull);
    final briefing = find.byType(MobileBriefing);
    expect(briefing, findsOne);
    expect(tester.getTopLeft(briefing).dx, greaterThanOrEqualTo(425));

    // The gallery opened there goes back there.
    final gallery = find.byKey(const ValueKey('mobile-gallery'));
    await tester.scrollUntilVisible(
      gallery,
      200,
      scrollable: find
          .descendant(
            of: find.byType(MobileDocumentHome),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await settle(tester);
    await tester.tap(gallery);
    await settle(tester);
    expect(briefing, findsNothing);
    await tester.runAsync(home.escapeBack);
    await settle(tester);
    expect(briefing, findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (from, to, name) in const [
    (cover, open, 'folded: back is the first page, unfolded too'),
    (open, cover, 'unfolded: back is the archive, folded too'),
  ]) {
    testWidgets('a document opened from the archive $name', (tester) async {
      final home = await start(tester, from);
      final dir = Directory.systemTemp.createTempSync('folio_first_doc_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/not.txt')..writeAsStringSync('Deneme');
      await tester.tap(
        from == cover
            ? find.byKey(const ValueKey('mobile-search'))
            : find.byIcon(Icons.grid_view_rounded).first,
      );
      await settle(tester);
      expect(find.byType(MobileDocumentHome), findsNothing);
      expect(find.byType(DesktopHome), findsNothing);
      await tester.runAsync(() => home.openPaths([file.path]));
      await settle(tester);
      expect(home.showsLibrary, isFalse);
      await tester.runAsync(home.escapeBack);
      await settle(tester);
      expect(home.showsLibrary, isTrue);
      final first = from == cover;
      expect(find.byType(MobileDocumentHome), first ? findsOne : findsNothing);
      expect(find.byType(DesktopHome), findsNothing);

      tester.view.physicalSize = to;
      await settle(tester);
      expect(find.byType(DesktopHome), first ? findsOne : findsNothing);
      expect(find.byType(MobileDocumentHome), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('unfolded, the archive goes back to the first page', (
    tester,
  ) async {
    final home = await start(tester, open);
    await tester.tap(find.byIcon(Icons.grid_view_rounded).first);
    await settle(tester);
    expect(find.byType(DesktopHome), findsNothing);
    await tester.runAsync(home.escapeBack);
    await settle(tester);
    expect(find.byType(DesktopHome), findsOne);
    // From the first page back changes nothing here.
    await tester.runAsync(home.escapeBack);
    await settle(tester);
    expect(find.byType(DesktopHome), findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on the cover screen the search opens the archive, and back '
      'goes to the first page', (tester) async {
    final home = await start(tester, cover);
    expect(find.byType(MobileBriefing), findsOne);
    await tester.tap(find.byKey(const ValueKey('mobile-search')));
    await settle(tester);
    expect(find.byType(MobileDocumentHome), findsNothing);
    await tester.runAsync(home.escapeBack);
    await settle(tester);
    expect(find.byType(MobileBriefing), findsOne);
    await tester.pumpWidget(const SizedBox());
  });
}
