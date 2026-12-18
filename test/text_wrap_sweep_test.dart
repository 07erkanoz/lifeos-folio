import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/main.dart';
import 'package:evrak_convert/services/search/library_controller.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';

import 'support/real_fonts.dart';

/// Where a long sentence on a link may take two lines at word ends.
const _mayWrap = {'UYAP bağlantısı nasıl çalışır?'};

final found = <String>{};

bool _inControl(Element e) {
  var hit = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is ButtonStyleButton ||
        w is RawChip ||
        w is Chip ||
        w is ChoiceChip ||
        w is ActionChip ||
        w is FilterChip ||
        w is InputChip ||
        w is Tab ||
        w is SegmentedButton ||
        w is NavigationDestination ||
        w is NavigationRailDestination ||
        w is TabBar ||
        w is ToggleButtons) {
      hit = true;
      return false;
    }
    if (w is Scaffold) return false;
    return true;
  });
  return hit;
}

void scan(WidgetTester tester, String where) {
  for (final e in find.byType(RichText).evaluate()) {
    final p = e.renderObject;
    if (p is! RenderParagraph || !p.hasSize || p.size.isEmpty) continue;
    final text = p.text.toPlainText().replaceAll('\n', ' ').trim();
    if (text.isEmpty || text.length < 2) continue;
    final rich = e.widget as RichText;
    final single = TextPainter(
      text: p.text,
      textDirection: TextDirection.ltr,
      textScaler: rich.textScaler,
      maxLines: 1,
    )..layout();
    final oneLine = single.height;
    single.dispose();
    final lines = (p.size.height / oneLine).round();
    final broken =
        lines > 1 &&
        p.getMinIntrinsicWidth(double.infinity) > p.size.width + 0.5;
    final control = _inControl(e);
    final explicit = p.text.toPlainText().contains('\n');
    if (broken) {
      found.add(
        'KELİME BÖLÜNDÜ  "$text"  ($where, ${p.size.width.toStringAsFixed(0)} px)',
      );
    } else if (control && lines > 1 && !explicit && !_mayWrap.contains(text)) {
      found.add('DÜĞME ${lines} SATIR  "$text"  ($where)');
    }
  }
}

/// Words that fall to the next line where they should not: a button's,
/// a chip's or a tab's label on two lines, or a single word broken across
/// lines because the space left for it is narrower than the word. On the
/// first screen, the archive, the phone's menu and the settings, on Android
/// and a computer, from a small phone to a wide monitor, at 1 to 2 times
/// the type ("Ayar-lar" beside the theme switch, "Dosya / Aç", "Yazı
/// boy-utu", "Sis-tem").
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadRealFonts();
    await loadInter();
  });
  tearDownAll(() {
    final list = found.toList()..sort();
    expect(list, isEmpty, reason: list.join('\n'));
  });

  for (final os in [TargetPlatform.android, TargetPlatform.linux]) {
    for (final (w, h) in const [
      (360.0, 800.0),
      (412.0, 915.0),
      (673.0, 841.0),
      (768.0, 1024.0),
      (1024.0, 768.0),
      (1280.0, 800.0),
      (1920.0, 1080.0),
    ]) {
      if (os == TargetPlatform.linux && w < 1000) continue;
      for (final type in const [1.0, 1.3, 1.6, 2.0]) {
        testWidgets('${os.name} ${w.toInt()}x${h.toInt()} x$type', (
          tester,
        ) async {
          debugDefaultTargetPlatformOverride = os;
          tester.view.physicalSize = Size(w, h);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = type;
          final dir = (await tester.runAsync(
            () => Directory.systemTemp.createTemp('folio-wrap-'),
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
          final tag = '${os.name} ${w.toInt()}x${h.toInt()} x$type';
          tester.takeException();
          scan(tester, 'ana ekran, $tag');
          final search = find.byKey(const ValueKey('mobile-search'));
          if (search.evaluate().isNotEmpty) {
            await tester.tap(search);
            await tester.pumpAndSettle();
            tester.takeException();
            scan(tester, 'arşiv, $tag');
            // Back to the first screen: the archive is a state of it, not
            // a page of its own.
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpWidget(
              EvrakConvertApp(library: library, appearance: appearance),
            );
            await tester.pumpAndSettle();
          }
          final menu = find.byKey(const ValueKey('mobile-menu'));
          if (menu.evaluate().isNotEmpty) {
            await tester.tap(menu);
            await tester.pumpAndSettle();
            scan(tester, 'yan menü, $tag');
            final s = find.byKey(const ValueKey('drawer-settings'));
            if (s.evaluate().isNotEmpty) {
              await tester.tap(s);
              await tester.pumpAndSettle();
              tester.takeException();
              scan(tester, 'ayarlar, $tag');
            }
          } else {
            final s = find.byTooltip('Ayarlar');
            if (s.evaluate().isNotEmpty) {
              await tester.tap(s.first);
              await tester.pumpAndSettle();
              tester.takeException();
              scan(tester, 'ayarlar, $tag');
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            library.dispose();
            appearance.dispose();
            await Future<void>.delayed(const Duration(milliseconds: 100));
            await dir.delete(recursive: true);
          });
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          tester.view.reset();
          debugDefaultTargetPlatformOverride = null;
        });
      }
    }
  }
}
