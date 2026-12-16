import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';

/// [wanted] made small enough to fit the screen's free area, a dock or a
/// panel left uncovered: on a 1280×800 or 1366×768 laptop a window 800 tall
/// hid its bottom buttons behind the dock. Wayland does not tell where the
/// dock is, so a tenth of the height and a twentieth of the width are kept
/// free whatever the screen says. Never below [minimum].
Size fitToScreen(Size wanted, Size screen, {Size minimum = Size.zero}) {
  if (screen.isEmpty) return wanted;
  return Size(
    math.max(minimum.width, math.min(wanted.width, screen.width * 0.95)),
    math.max(minimum.height, math.min(wanted.height, screen.height * 0.9)),
  );
}

/// [fitToScreen] on the primary screen; [wanted] itself when the screen
/// cannot be read.
Future<Size> fitToPrimaryScreen(Size wanted, {Size minimum = Size.zero}) async {
  try {
    final display = await screenRetriever.getPrimaryDisplay();
    return fitToScreen(
      wanted,
      display.visibleSize ?? display.size,
      minimum: minimum,
    );
  } catch (_) {
    return wanted;
  }
}

/// The main window's least size where the screen has room for it.
const preferredMinimumWindow = Size(900, 600);

/// Below this the window is not made smaller, however small the screen.
const smallestWindow = Size(640, 420);

/// The main window's least size on [screen]'s free area: 900×600 where it
/// fits, otherwise the free area itself. A 1366×768 laptop at 150% has
/// about 911×512 points before its taskbar; a minimum of 600 tall put the
/// window's bottom, its status line and dialog buttons, off the screen.
Size minimumWindowFor(Size screen) {
  if (screen.isEmpty) return preferredMinimumWindow;
  final free = fitToScreen(preferredMinimumWindow, screen);
  return Size(
    math.max(smallestWindow.width, free.width),
    math.max(smallestWindow.height, free.height),
  );
}

/// The display a window's [bounds] are mostly on: the one holding its
/// centre, else the primary one. Null when there is none.
Display? displayFor(List<Display> displays, Display? primary, Rect? bounds) {
  if (bounds != null) {
    final centre = bounds.center;
    for (final d in displays) {
      final origin = d.visiblePosition ?? Offset.zero;
      if ((origin & (d.visibleSize ?? d.size)).contains(centre)) return d;
    }
  }
  return primary ?? (displays.isEmpty ? null : displays.first);
}

/// [minimumWindowFor] the display the window is on ([bounds]), or the
/// primary one before it is placed; 900×600 when no display can be read.
Future<Size> minimumWindowOnScreen({Rect? bounds}) async {
  try {
    final displays = await screenRetriever.getAllDisplays();
    final primary = await screenRetriever.getPrimaryDisplay();
    final display = displayFor(displays, primary, bounds);
    if (display == null) return preferredMinimumWindow;
    return minimumWindowFor(display.visibleSize ?? display.size);
  } catch (_) {
    return preferredMinimumWindow;
  }
}
