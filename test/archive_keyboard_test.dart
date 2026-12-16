import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/main.dart';
import 'package:evrak_convert/services/search/library_controller.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';

import 'support/real_fonts.dart';

/// The phone's archive with the keyboard up: on a small phone, one held on
/// its side or with large type, the search field, its filters, the sort
/// chips and the results heading took more than the keyboard left, and ran
/// off the bottom over the index line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadRealFonts();
    // Folio's own words are set in Inter; Ahem's would be a fifth wider.
    final inter = FontLoader('Inter');
    for (final cut in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      inter.addFont(
        Future.value(
          ByteData.sublistView(
            File('fonts/ui/Inter-$cut.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await inter.load();
  });

  for (final (w, h) in const [
    (320.0, 568.0),
    (360.0, 800.0),
    (390.0, 844.0),
    (568.0, 320.0),
    (844.0, 390.0),
  ]) {
    for (final type in const [1.0, 1.3, 1.6, 2.0]) {
      testWidgets('archive at ${w.toInt()}x${h.toInt()}, type x$type, '
          'keyboard up', (tester) async {
        tester.view.physicalSize = Size(w, h);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = type;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.view.reset);
        final dir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('folio-archive-keys-'),
        ))!;
        final library = LibraryController(
          databasePath: ':memory:',
          watchFolders: false,
        );
        final appearance = ThemeController(
          settingsPath: '${dir.path}/theme.json',
        );
        await tester.runAsync(library.initialize);
        await tester.pumpWidget(
          EvrakConvertApp(library: library, appearance: appearance),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mobile-search')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'archive opened');

        await tester.showKeyboard(find.byType(TextField).first);
        tester.view.viewInsets = FakeViewPadding(bottom: h < 500 ? 180 : 290);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'keyboard up');
        // The field and its options stay within reach above the keyboard.
        final field = tester.getRect(find.byType(TextField).first);
        expect(field.bottom, lessThanOrEqualTo(h - (h < 500 ? 180 : 290)));
        await tester.tap(find.byTooltip('Arama seçenekleri'));
        await tester.pumpAndSettle();
        expect(find.text('Tam ifade'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          library.dispose();
          appearance.dispose();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.runAsync(() => dir.delete(recursive: true));
      });
    }
  }
}
