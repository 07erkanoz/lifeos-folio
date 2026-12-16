import 'package:evrak_convert/services/desktop/screen_fit.dart';
import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a window fits a small laptop screen, its dock left free', () {
    expect(
      fitToScreen(const Size(1200, 800), const Size(1280, 800)),
      const Size(1200, 720),
    );
    final small = fitToScreen(const Size(1200, 800), const Size(1366, 768));
    expect(small.height, lessThan(768 - 48));
  });

  test('a large screen keeps the size wanted', () {
    expect(
      fitToScreen(const Size(1200, 800), const Size(1920, 1080)),
      const Size(1200, 800),
    );
  });

  test('never below the minimum, and an unread screen changes nothing', () {
    expect(
      fitToScreen(
        const Size(1200, 800),
        const Size(800, 600),
        minimum: const Size(900, 600),
      ),
      const Size(900, 600),
    );
    expect(
      fitToScreen(const Size(1200, 800), Size.zero),
      const Size(1200, 800),
    );
  });

  group('the main window\'s least size', () {
    test('900×600 wherever it fits', () {
      expect(minimumWindowFor(const Size(1920, 1040)), const Size(900, 600));
      expect(minimumWindowFor(const Size(1366, 728)), const Size(900, 600));
    });

    test('a 1366×768 laptop at 150% and 200%: within the free area', () {
      // 1366×768 at 150%: about 911×512 points, the taskbar not counted.
      final at150 = minimumWindowFor(const Size(911, 512));
      expect(at150.width, lessThanOrEqualTo(911));
      expect(at150.height, lessThanOrEqualTo(512));
      expect(at150.height, lessThan(600));
      // 1920×1080 at 200%: 960×540.
      expect(minimumWindowFor(const Size(960, 540)).height, lessThan(540));
    });

    test('never below the smallest, and an unread screen keeps 900×600', () {
      expect(minimumWindowFor(const Size(400, 300)), smallestWindow);
      expect(minimumWindowFor(Size.zero), preferredMinimumWindow);
    });

    test('the window is on the display that holds its centre', () {
      const laptop = Display(
        id: 'a',
        size: Size(911, 512),
        visiblePosition: Offset.zero,
        visibleSize: Size(911, 480),
      );
      const monitor = Display(
        id: 'b',
        size: Size(1920, 1080),
        visiblePosition: Offset(911, 0),
        visibleSize: Size(1920, 1040),
      );
      final both = [laptop, monitor];
      expect(
        displayFor(both, laptop, const Rect.fromLTWH(1200, 100, 900, 600)),
        monitor,
      );
      expect(
        displayFor(both, monitor, const Rect.fromLTWH(10, 10, 600, 400)),
        laptop,
      );
      // Its monitor taken away: the window is nowhere, the primary counts.
      expect(
        displayFor([laptop], laptop, const Rect.fromLTWH(1200, 100, 900, 600)),
        laptop,
      );
      expect(displayFor(const [], null, null), isNull);
    });
  });
}
