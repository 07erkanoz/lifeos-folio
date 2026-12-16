import 'dart:io';
import 'dart:ui';

import 'package:evrak_convert/main.dart';
import 'package:evrak_convert/services/search/library_controller.dart';
import 'package:evrak_convert/ui/home_page.dart';
import 'package:evrak_convert/ui/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A window opened across a hinge, or a Fold held half open like a book:
/// the home page used to run its page under the fold. It now starts the
/// page on the far side; a Fold lying flat is left as it was.
void main() {
  MediaQueryData media(List<DisplayFeature> features) =>
      MediaQueryData(size: const Size(1000, 800), displayFeatures: features);

  test('only a hinge, or a fold held half open, from top to bottom', () {
    const hinge = DisplayFeature(
      bounds: Rect.fromLTWH(490, 0, 20, 800),
      type: DisplayFeatureType.hinge,
      state: DisplayFeatureState.unknown,
    );
    expect(separatingHinge(media([hinge])), hinge.bounds);
    const book = DisplayFeature(
      bounds: Rect.fromLTWH(500, 0, 0, 800),
      type: DisplayFeatureType.fold,
      state: DisplayFeatureState.postureHalfOpened,
    );
    expect(separatingHinge(media([book])), book.bounds);
    const flat = DisplayFeature(
      bounds: Rect.fromLTWH(500, 0, 0, 800),
      type: DisplayFeatureType.fold,
      state: DisplayFeatureState.postureFlat,
    );
    expect(separatingHinge(media([flat])), isNull);
    // Held like a laptop: the fold runs across, and is the editor's affair.
    const tabletop = DisplayFeature(
      bounds: Rect.fromLTWH(0, 400, 1000, 0),
      type: DisplayFeatureType.fold,
      state: DisplayFeatureState.postureHalfOpened,
    );
    expect(separatingHinge(media([tabletop])), isNull);
    const notch = DisplayFeature(
      bounds: Rect.fromLTWH(480, 0, 40, 800),
      type: DisplayFeatureType.cutout,
      state: DisplayFeatureState.unknown,
    );
    expect(separatingHinge(media([notch])), isNull);
    expect(separatingHinge(media(const [])), isNull);
  });

  for (final (name, feature, moved) in const [
    (
      'a hinge',
      DisplayFeature(
        bounds: Rect.fromLTWH(490, 0, 20, 800),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.unknown,
      ),
      true,
    ),
    (
      'a fold lying flat',
      DisplayFeature(
        bounds: Rect.fromLTWH(500, 0, 0, 800),
        type: DisplayFeatureType.fold,
        state: DisplayFeatureState.postureFlat,
      ),
      false,
    ),
  ]) {
    testWidgets('the home page with $name', (tester) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.displayFeatures = [feature];
      addTearDown(tester.view.reset);
      final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('folio-hinge-'),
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
      expect(tester.takeException(), isNull);
      final room = tester.getRect(find.byKey(const ValueKey('panel-room')));
      if (moved) {
        expect(room.right, feature.bounds.right);
      } else {
        expect(room.right, lessThan(feature.bounds.left));
      }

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
