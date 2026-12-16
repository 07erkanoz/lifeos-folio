import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/main.dart';
import 'package:evrak_convert/services/search/library_controller.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';

import 'support/real_fonts.dart';

/// The first screen's heading at phone and tablet widths with large type.
/// On a phone the name wrapped and its second line was lost under the bar;
/// on a tablet the row ran off the right edge, the new document button with
/// it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadRealFonts();
    await loadInter();
  });

  Future<void> open(WidgetTester tester, Size size, double type) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = type;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('folio-heading-'),
    ))!;
    final library = LibraryController(
      databasePath: ':memory:',
      watchFolders: false,
    );
    final appearance = ThemeController(settingsPath: '${dir.path}/theme.json');
    await tester.runAsync(library.initialize);
    await tester.pumpWidget(
      EvrakConvertApp(library: library, appearance: appearance),
    );
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        library.dispose();
        appearance.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await dir.delete(recursive: true);
      });
    });
  }

  for (final width in const [280.0, 360.0, 390.0]) {
    for (final type in const [1.0, 1.6, 2.0]) {
      testWidgets('phone ${width.toInt()} wide, type x$type: the name is one '
          'line', (tester) async {
        await open(tester, Size(width, 800), type);
        expect(tester.takeException(), isNull);
        // The bar the menu button is in.
        final bar = find
            .ancestor(
              of: find.byKey(const ValueKey('mobile-menu')),
              matching: find.byType(Row),
            )
            .first;
        final shown = find.descendant(
          of: bar,
          matching: find.byWidgetPredicate(
            (w) => w is Text && (w.data == 'LifeOS Folio' || w.data == 'Folio'),
          ),
        );
        expect(shown, findsOneWidget);
        final text = tester.widget<Text>(shown);
        expect(text.maxLines, 1);
        // The whole name where it fits.
        if (width >= 390 && type == 1.0) expect(text.data, 'LifeOS Folio');
        expect(tester.getRect(shown).bottom, lessThanOrEqualTo(56));
      });
    }
  }

  for (final (size, type) in const [
    (Size(700, 900), 1.6),
    (Size(700, 900), 2.0),
    (Size(768, 1024), 2.0),
    (Size(1280, 800), 1.0),
  ]) {
    testWidgets('tablet ${size.width.toInt()} wide, type x$type: the new '
        'document button is on screen', (tester) async {
      await open(tester, size, type);
      expect(tester.takeException(), isNull);
      final button = find.byTooltip('Yeni belge oluştur');
      expect(button, findsOneWidget);
      expect(tester.getRect(button).right, lessThanOrEqualTo(size.width));
      // The full name where there is room for it.
      expect(
        find.text('Yeni belge oluştur'),
        size.width >= 1000 ? findsOneWidget : findsNothing,
      );
    });
  }
}
