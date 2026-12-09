import 'dart:io';

import 'package:evrak_convert/ofis_app.dart';
import 'package:evrak_convert/services/platform/app_edition.dart';
import 'package:evrak_convert/services/platform/app_language.dart';
import 'package:evrak_convert/services/platform/document_scan.dart';
import 'package:evrak_convert/ui/ofis/ofis_phone.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';
import 'package:evrak_convert/ui/widgets/default_viewer_dialog.dart';
import 'package:evrak_convert/ui/widgets/pdf_tools_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// LifeOS Ofis on a phone (docs/design/ofis-mobil-taslak.png).
void main() {
  setUp(() {
    AppEdition.current = AppEdition.ofis;
    AppLanguage.instance.chosen = const Locale('tr');
  });
  tearDown(() {
    AppEdition.current = AppEdition.folio;
    AppLanguage.instance.chosen = null;
    DocumentScan.debugAvailable = null;
  });

  Future<void> phone(WidgetTester tester, {String? path}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OfisApp(path: path));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the first page: open, scan, new, the tools, no desktop '
      'cards', (tester) async {
    DocumentScan.debugAvailable = true;
    await phone(tester);
    expect(find.byKey(const ValueKey('ofis-phone-home')), findsOneWidget);
    expect(find.byKey(const ValueKey('ofis-home-page')), findsNothing);
    for (final key in [
      'ofis-phone-open',
      'ofis-phone-scan',
      'ofis-phone-new',
      'ofis-phone-tools',
      'ofis-phone-settings',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('no scanner, no Tara', (tester) async {
    DocumentScan.debugAvailable = false;
    await phone(tester);
    expect(find.byKey(const ValueKey('ofis-phone-scan')), findsNothing);
  });

  testWidgets('Yeni offers Word, UDF, text and a PDF of pictures; Word '
      'opens the editor, and back comes home', (tester) async {
    await phone(tester);
    await tester.tap(find.byKey(const ValueKey('ofis-phone-new')));
    await tester.pumpAndSettle();
    for (final choice in OfisNewChoice.values) {
      expect(find.byKey(ValueKey('ofis-new-${choice.name}')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('ofis-new-word')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ofis-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('ofis-phone-home')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('ofis-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ofis-phone-home')), findsOneWidget);
  });

  testWidgets('a new plain text and a new UDF open in the editor', (
    tester,
  ) async {
    await phone(tester);
    for (final choice in ['text', 'udf']) {
      await tester.tap(find.byKey(const ValueKey('ofis-phone-new')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('ofis-new-$choice')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ofis-back')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: choice);
      await tester.tap(find.byKey(const ValueKey('ofis-back')));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a document opens with its row of actions, and back leads '
      'home', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ofis_phone');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/notlar.txt')..writeAsStringSync('Merhaba');
    await phone(tester, path: file.path);
    expect(find.text('notlar.txt'), findsOneWidget);
    for (final key in [
      'ofis-preview-share',
      'ofis-preview-tools',
      'ofis-preview-print',
      'ofis-edit',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    await tester.tap(find.byKey(const ValueKey('ofis-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ofis-phone-home')), findsOneWidget);
  });

  testWidgets('full screen: the document alone, and out again', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ofis_phone');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/notlar.txt')..writeAsStringSync('Merhaba');
    await phone(tester, path: file.path);
    await tester.tap(find.byKey(const ValueKey('ofis-fullscreen')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('ofis-back')), findsNothing);
    expect(find.byKey(const ValueKey('ofis-edit')), findsNothing);
    expect(find.byKey(const ValueKey('ofis-exit-fullscreen')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ofis-exit-fullscreen')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('ofis-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('ofis-edit')), findsOneWidget);
  });

  testWidgets('the settings make Ofis the app documents open in, by '
      'Ofis\'s own name', (tester) async {
    await phone(tester);
    final context = tester.element(
      find.byKey(const ValueKey('ofis-phone-home')),
    );
    final appearance = ThemeController(settingsPath: '/nonexistent/a.json');
    // ignore: unawaited_futures
    showOfisSettings(context, appearance, defaultApp: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ofis-settings-default-app')));
    await tester.pumpAndSettle();
    expect(find.byType(DefaultViewerDialog), findsOneWidget);
    expect(find.textContaining('LifeOS Ofis'), findsWidgets);
    expect(find.textContaining('LifeOS Folio'), findsNothing);
  });

  testWidgets('no default app on an iPhone', (tester) async {
    await phone(tester);
    final context = tester.element(
      find.byKey(const ValueKey('ofis-phone-home')),
    );
    final appearance = ThemeController(settingsPath: '/nonexistent/a.json');
    // ignore: unawaited_futures
    showOfisSettings(context, appearance, defaultApp: false);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ofis-settings-default-app')),
      findsNothing,
    );
  });

  testWidgets('the tools page: the ones made open, the others say Yakında', (
    tester,
  ) async {
    await phone(tester);
    await tester.tap(find.byKey(const ValueKey('ofis-phone-tools')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ofis-tools')), findsOneWidget);
    for (final tool in OfisTool.values) {
      expect(find.byKey(ValueKey('ofis-tool-${tool.name}')), findsOneWidget);
    }
    // Three groups after the first, below the screen at first.
    expect(find.text('Yakında'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('ofis-tool-rotate')));
    await tester.pump();
    expect(find.text('Bu araç bir sonraki sürümde gelecek.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Canlı belge opens its sheet: a code to join with, or a '
      'document to share', (tester) async {
    await phone(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('ofis-phone-live')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ofis-phone-live')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ofis-phone-home')), findsOneWidget);
    expect(
      find.byType(BottomSheet).evaluate().isNotEmpty ||
          find.byType(Dialog).evaluate().isNotEmpty,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a PDF a tool made opens in Ofis, not in a window of its own', (
    tester,
  ) async {
    await phone(tester);
    expect(openMadePdf, isNotNull);
    await tester.pumpWidget(const SizedBox());
    expect(openMadePdf, isNull);
  });
}
