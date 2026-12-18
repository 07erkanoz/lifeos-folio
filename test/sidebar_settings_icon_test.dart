import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/main.dart';
import 'package:evrak_convert/services/search/library_controller.dart';
import 'package:evrak_convert/ui/library/library_sidebar.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';

import 'support/real_fonts.dart';

/// The left panel's settings button beside the theme switch: on a tablet
/// the word "Ayarlar" fell under its icon. On Android and iOS it is the icon
/// alone, named by its tooltip; on a computer it keeps its word.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadRealFonts();
    await loadInter();
  });

  Future<void> open(WidgetTester tester, double type) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = type;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('folio-sidebar-'),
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

  Finder inSidebar(Finder f) =>
      find.descendant(of: find.byType(LibrarySidebar), matching: f);

  for (final os in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final type in const [1.0, 1.3]) {
      testWidgets('${os.name}, type x$type: the icon alone', (tester) async {
        debugDefaultTargetPlatformOverride = os;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await open(tester, type);
        expect(tester.takeException(), isNull);
        expect(find.byType(LibrarySidebar), findsOneWidget);
        final button = inSidebar(
          find.byKey(const ValueKey('sidebar-settings')),
        );
        expect(button, findsOneWidget);
        expect(tester.widget(button), isA<IconButton>());
        expect(inSidebar(find.text('Ayarlar')), findsNothing);
        expect(inSidebar(find.byTooltip('Ayarlar')), findsOneWidget);
        debugDefaultTargetPlatformOverride = null;
      });
    }
  }

  testWidgets('on a computer the button keeps its word', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await open(tester, 1);
    final button = inSidebar(find.byKey(const ValueKey('sidebar-settings')));
    expect(tester.widget(button), isA<TextButton>());
    expect(inSidebar(find.text('Ayarlar')), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
