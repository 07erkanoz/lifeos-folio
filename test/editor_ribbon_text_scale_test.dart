import 'package:evrak_convert/services/editor/editor_drafts.dart';
import 'package:evrak_convert/ui/widgets/editor_ribbon.dart';
import 'package:evrak_convert/ui/widgets/editor_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/real_fonts.dart';

/// On a wide screen the toolbar was 88 pixels whatever the text size; at
/// 1.6 and 2 times the group names under the tools ran 1 and 7 pixels past
/// its bottom and were cut off.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadRealFonts();
    await loadInter();
  });

  test('the height grows with the type, never below 88', () {
    expect(ribbonHeight(TextScaler.noScaling), 88);
    expect(ribbonHeight(const TextScaler.linear(1.3)), 88);
    expect(ribbonHeight(const TextScaler.linear(1.6)), 91);
    expect(ribbonHeight(const TextScaler.linear(2)), 97);
  });

  for (final (w, h) in const [
    (1024.0, 768.0),
    (1280.0, 720.0),
    (1920.0, 1080.0),
  ]) {
    for (final hostTabs in [true, false]) {
      for (final type in const [1.0, 1.3, 1.6, 2.0]) {
        testWidgets('${w.toInt()}x${h.toInt()}, type x$type, '
            '${hostTabs ? 'ribbon' : 'toolbar'}: nothing cut off', (
          tester,
        ) async {
          tester.view.physicalSize = Size(w, h);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = type;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          addTearDown(tester.view.reset);
          addTearDown(() => editorRibbonTab.value = RibbonTab.home);
          for (final tab in hostTabs ? RibbonTab.values : [RibbonTab.home]) {
            editorRibbonTab.value = tab;
            await tester.pumpWidget(
              MaterialApp(
                localizationsDelegates: const [
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                  FlutterQuillLocalizations.delegate,
                ],
                home: Scaffold(
                  body: Column(
                    children: [
                      if (hostTabs) const EditorRibbonTabs(),
                      Expanded(
                        child: EditorWidget(
                          hostTabs: hostTabs,
                          draft: EditorDrafts().draft('new', 'Yeni evrak'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull, reason: tab.name);
            final bar = tester.getRect(
              find.byKey(const ValueKey('editor-toolbar')),
            );
            expect(
              bar.height,
              ribbonHeight(TextScaler.linear(type)),
              reason: tab.name,
            );
            await tester.pumpWidget(const SizedBox());
            await tester.pump(const Duration(seconds: 5));
          }
        });
      }
    }
  }
}
