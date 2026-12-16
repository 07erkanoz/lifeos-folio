import 'window_session.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../platform/app_directories.dart';
import '../platform/atomic_file.dart';
import '../voice/ajan_bridge.dart';
import 'global_shortcut.dart';
import 'kwin_palette_rule.dart';
import 'screen_fit.dart';
import 'linux_tray.dart';

class DesktopCompanion extends ChangeNotifier
    with WindowListener, TrayListener {
  bool enabled = false;
  bool busy = false;
  bool quick = false;

  /// The quick window draws nothing: set before it hides, so that the next
  /// time it is shown its last frame is not the palette (it flashed before
  /// Folio Ajan, 22 Kasım 2026).
  bool blank = false;

  /// A frame drawn before the window changes, at most a tenth of a second.
  Future<void> _drawn() async {
    // Tests draw no frames unless pumped: there it would wait for ever.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 100),
      );
    } catch (_) {}
  }

  bool shortcutReady = false;
  bool trayReady = false;
  bool _disposed = false;
  bool _switching = false;
  bool _returnToMain = false;
  bool _wasMaximized = false, _wasFullscreen = false;
  bool _quitting = false;
  Rect mainBounds = const Rect.fromLTWH(100, 100, 1200, 800);
  String? error;
  String shortcutLabel = const FolioShortcut().label;
  FolioShortcut shortcut = const FolioShortcut();

  /// Folio Ajan's full screen at a key of its own (KDE / Wayland, by the
  /// desktop's shortcut portal): Ctrl + Alt + J unless changed there.
  FolioShortcut ajanShortcut = const FolioShortcut(key: 'j');
  String ajanShortcutLabel = '';
  late final GlobalShortcut _global;
  final launches = StreamController<List<String>>();
  final VoidCallback? onQuit;
  final VoidCallback? onShowHome;
  final Future<bool> Function()? beforeClose;
  bool _closing = false;
  final WindowSession? windowSession;

  /// Linux's tray, Folio's own: a left click opens the quick search.
  late final LinuxTray _linuxTray = LinuxTray(
    onActivate: toggleQuick,
    onMenu: _menu,
  );
  bool _ownTray = false;

  /// Folio Ajan's "Ajan açıl" as the tray shows it: whether it listens;
  /// null while Folio Ajan cannot be used. Folio Ajan has no icon of its
  /// own: Folio's is the one place it is seen and stopped (22 Kasım 2026).
  bool? _ajanWake;

  /// "Ajan açıl" turned on or off from the tray.
  VoidCallback? onAjanWake;

  /// What Folio lets go of before it ends (Folio Ajan told to end).
  Future<void> Function()? beforeQuit;

  List<LinuxTrayItem> get _menuItems => [
    const LinuxTrayItem('search', 'Hızlı arama'),
    const LinuxTrayItem('jarvis', 'Folio Ajan'),
    if (_ajanWake case final wake?)
      LinuxTrayItem(
        'ajan-dinle',
        wake
            ? 'Folio Ajan “Ajan açıl”ı dinliyor · kapat'
            : 'Folio Ajan “Ajan açıl”ı dinlesin',
      ),
    const LinuxTrayItem('open', 'LifeOS Folio’yu aç'),
    const LinuxTrayItem.separator(),
    const LinuxTrayItem('quit', 'Tamamen çık'),
  ];

  String get _tooltip => _ajanWake == true
      ? 'Folio Ajan “Ajan açıl”ı dinliyor · sağ tık: menü'
      : 'Hızlı arama · sağ tık: menü';

  Menu get _trayMenu => Menu(
    items: [
      for (final i in _menuItems)
        i.key == null
            ? MenuItem.separator()
            : MenuItem(key: i.key, label: i.label),
    ],
  );

  /// The tray's line for "Ajan açıl" made to say [wake].
  Future<void> showAjanWake(bool? wake) async {
    if (_ajanWake == wake) return;
    _ajanWake = wake;
    await _showAjanWake();
  }

  /// [wake] said by the tray whether or not it said it already.
  Future<void> refreshAjanWake(bool? wake) async {
    _ajanWake = wake;
    await _showAjanWake();
  }

  /// The tray made to say [_ajanWake]: Folio's own one as soon as it is
  /// shown (before [trayReady] is set: the word came between, and the line
  /// was missing), appindicator's once ready.
  Future<void> _showAjanWake() async {
    if (_disposed || _quitting || (!_ownTray && !trayReady)) return;
    try {
      if (_ownTray) {
        await _linuxTray.show(
          asset: 'assets/branding/lifeos_folio.png',
          tooltip: _tooltip,
          items: _menuItems,
          dot: _ajanWake == true,
        );
      } else {
        await trayManager.setContextMenu(_trayMenu);
      }
    } catch (_) {}
  }

  Future<void> _letGo() async {
    try {
      await beforeQuit?.call().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> _destroyTray() async {
    if (_ownTray) {
      _ownTray = false;
      await _linuxTray.hide();
    } else {
      await trayManager.destroy();
    }
  }

  DesktopCompanion({
    this.onQuit,
    this.beforeClose,
    this.windowSession,
    this.onShowHome,
  }) {
    _global = GlobalShortcut((token) => toggleQuick(activationToken: token));
    _global.onDescription = (label) {
      shortcutLabel = label;
      _notify();
    };
    _global.onAjan = (token) => showJarvis(activationToken: token);
    _global.onAjanDescription = (label) {
      ajanShortcutLabel = label;
      _notify();
    };
    windowManager.addListener(this);
    trayManager.addListener(this);
  }
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool get usesDesktopShortcutSettings => _global.wayland;
  Future<void> configureDesktopShortcut() async {
    if (!enabled || !shortcutReady) {
      await configure(true);
      return;
    }
    try {
      if (_global.canConfigure) {
        await _global.configure();
      } else if (Platform.environment['XDG_CURRENT_DESKTOP']
              ?.toLowerCase()
              .contains('gnome') ==
          true) {
        final result = await Process.run('gnome-control-center', ['keyboard']);
        if (result.exitCode != 0) {
          throw StateError('GNOME klavye ayarları açılamadı.');
        }
      } else {
        error = 'Bu masaüstünde kısayolu sistem klavye ayarlarından değiştirebilirsiniz.';
      }
    } catch (e) {
      error = 'Kısayol ayarları açılamadı: $e';
    }
    _notify();
  }

  Future<File> get _settings async =>
      File('${(await folioSupportDirectory()).path}/quick-search.json');
  Future<void> load() async {
    await windowManager.setPreventClose(true);
    try {
      final data = jsonDecode(await (await _settings).readAsString()) as Map;
      final key = data['key'] as String? ?? 'space';
      final mods = data['modifiers'] as int? ?? 3;
      if (RegExp(r'^(space|[a-z0-9]|F([1-9]|1[0-2]))$').hasMatch(key) &&
          mods & 11 != 0) {
        shortcut = FolioShortcut(key: key, modifiers: mods & 15);
        shortcutLabel = shortcut.label;
      }
      final ajanKey = data['ajan_key'] as String? ?? 'j';
      final ajanMods = data['ajan_modifiers'] as int? ?? 3;
      if (RegExp(r'^(space|[a-z0-9]|F([1-9]|1[0-2]))$').hasMatch(ajanKey) &&
          ajanMods & 11 != 0) {
        ajanShortcut = FolioShortcut(key: ajanKey, modifiers: ajanMods & 15);
      }
      if (data['enabled'] == true) await configure(true, persist: false);
    } on FileSystemException {
      /* Optional until explicitly enabled. */
    } catch (e) {
      error = 'Hızlı arama ayarı yüklenemedi: $e';
    }
    _notify();
  }

  Future<bool> _trayHostAvailable() async {
    if (!Platform.isLinux) return true;
    final bus = DBusClient.session();
    try {
      final watcher = DBusRemoteObject(
        bus,
        name: 'org.kde.StatusNotifierWatcher',
        path: DBusObjectPath('/StatusNotifierWatcher'),
      );
      return (await watcher
              .getProperty(
                'org.kde.StatusNotifierWatcher',
                'IsStatusNotifierHostRegistered',
              )
              .timeout(const Duration(seconds: 2)))
          .asBoolean();
    } catch (_) {
      return false;
    } finally {
      await bus.close();
    }
  }

  Future<void> configure(
    bool value, {
    FolioShortcut? binding,
    bool persist = true,
  }) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    _notify();
    try {
      enabled = value;
      if (binding != null) shortcut = binding;
      shortcutLabel = shortcut.label;
      await _global.unregister();
      shortcutReady = false;
      var own = false;
      if (value && Platform.isLinux && !_ownTray) {
        try {
          await _linuxTray.show(
            asset: 'assets/branding/lifeos_folio.png',
            tooltip: _tooltip,
            items: _menuItems,
            dot: _ajanWake == true,
          );
          own = _ownTray = true;
        } catch (_) {
          // No StatusNotifierWatcher: appindicator's tray below.
        }
      } else if (value && _ownTray) {
        own = true;
      }
      if (value && !own) {
        await trayManager.setIcon(
          Platform.isWindows
              ? 'assets/branding/folio_tray.ico'
              : 'assets/branding/lifeos_folio.png',
        );
        if (!Platform.isLinux) {
          await trayManager.setToolTip('LifeOS Folio · Hızlı arama');
        }
        await trayManager.setContextMenu(_trayMenu);
      }
      if (value) {
        trayReady = await _trayHostAvailable();
        try {
          shortcutLabel = await _global.register(shortcut, ajan: ajanShortcut);
          shortcutReady = true;
        } catch (e) {
          error = _global.wayland
              ? 'Masaüstü kısayolu etkinleştirilemedi. Sistem klavye ayarlarında “${Platform.resolvedExecutable} --quick-search” komutuna kısayol atayabilirsiniz. ($e)'
              : 'Kısayol atanamadı. Başka bir tuş birleşimi deneyin. ($e)';
        }
        if (!trayReady) {
          error =
              '${error == null ? '' : '$error\n'}Bu oturumda sistem tepsisi görünmüyor. GNOME’da AppIndicator desteği gerekir.';
        }
      } else {
        await _destroyTray();
        trayReady = false;
      }
      // Native close always passes through the unsaved-document guard. Only
      // hide after approval when there is an OS entry point to return through.
      await windowManager.setPreventClose(true);
      if (persist) {
        await replaceFileIfChanged(
          await _settings,
          utf8.encode(
            jsonEncode({
              'enabled': enabled,
              ...shortcut.toMap(),
              'ajan_key': ajanShortcut.key,
              'ajan_modifiers': ajanShortcut.modifiers,
            }),
          ),
        );
      }
    } catch (e) {
      error = 'Arka plan modu etkinleştirilemedi: $e';
      enabled = false;
      await _global.unregister();
      try {
        await _destroyTray();
        await windowManager.setPreventClose(true);
      } catch (_) {}
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Waits, a second at most, for the compositor to have done what was
  /// asked of the window.
  static Future<void> _settled(Future<bool> Function() done) async {
    for (var i = 0; i < 20 && !await done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> _present(String? token) async {
    await windowManager.show();
    await windowManager.focus();
    try {
      await GlobalShortcut.channel.invokeMethod('activate', token ?? '');
    } catch (_) {}
  }

  /// The palette's window: its card edge to edge. A margin for a shadow
  /// showed as a band around it (22 Kasım 2026).
  static const paletteWindow = Size(720, 540);

  /// Its title while it is the palette: KWin centres it by this.
  static const paletteTitle = 'Folio hızlı arama';

  Future<void> toggleQuick({String? activationToken}) async {
    if (_switching || _disposed || _quitting) return;
    if (quick && await windowManager.isVisible()) {
      await dismiss();
      return;
    }
    await _openQuick(activationToken);
  }

  /// The quick window from the main window or from hidden: the palette.
  Future<void> _openQuick(String? activationToken) async {
    _switching = true;
    try {
      _returnToMain = !quick && await windowManager.isVisible();
      if (!quick) {
        await windowSession?.save();
        if (windowSession != null) windowSession!.suspended = true;
        _wasMaximized = await windowManager.isMaximized();
        _wasFullscreen = await windowManager.isFullScreen();
        if (!_wasMaximized && !_wasFullscreen) {
          mainBounds = await windowManager.getBounds();
        }
        // Out of full screen and maximized while still shown: a hidden
        // window's are not changed on Wayland (KWin), and the palette came
        // at the main window's size, a small search inside a large window
        // (measured under a virtual KWin, 21 Ekim 2026).
        if (_wasFullscreen) {
          await windowManager.setFullScreen(false);
          await _settled(() async => !await windowManager.isFullScreen());
        }
        if (_wasMaximized) {
          await windowManager.unmaximize();
          await _settled(() async => !await windowManager.isMaximized());
        }
      }
      await windowManager.hide();
      if (await windowManager.isFullScreen()) {
        await windowManager.setFullScreen(false);
      }
      if (await windowManager.isMaximized()) await windowManager.unmaximize();
      await windowManager.setMinimumSize(const Size(560, 420));
      await windowManager.setSkipTaskbar(true);
      await windowManager.setSize(paletteWindow);
      await KwinPaletteRule.ensure(paletteTitle);
      await windowManager.setTitle(paletteTitle);
      await windowManager.center();
      quick = true;
      blank = false;
      _notify();
      // A hidden GTK window does not produce frames. Present before waiting
      // for any paint; awaiting endOfFrame here would leave the app hidden.
      await _present(activationToken);
      // Centred by KWin as soon as it has the palette's size.
      unawaited(KwinPaletteRule.center(paletteTitle, size: paletteWindow));
      // Started cold, the runner's maximize (or a full screen left by the
      // last session) lands only once shown: undone here, or the palette
      // fills the screen (21 Kasım 2026).
      if (await windowManager.isFullScreen()) {
        await windowManager.setFullScreen(false);
        await _settled(() async => !await windowManager.isFullScreen());
      }
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
        await _settled(() async => !await windowManager.isMaximized());
      }
      await windowManager.setSize(paletteWindow);
      await windowManager.center();
    } catch (e) {
      error = 'Hızlı arama açılamadı: $e';
      quick = false;
      if (windowSession != null) windowSession!.suspended = false;
      _notify();
      await windowManager.setSkipTaskbar(false);
      await _present(null);
    } finally {
      _switching = false;
    }
  }

  Future<void> showMain({
    List<String> paths = const [],
    bool showHome = true,
  }) async {
    if (_switching || _disposed || _quitting) return;
    _switching = true;
    try {
      if (quick) {
        await windowManager.setTitle('LifeOS Folio');
        // Out of the palette's full screen while still shown: a hidden
        // window's is not changed on Wayland (KWin).
        if (await windowManager.isFullScreen()) {
          await windowManager.setFullScreen(false);
          await _settled(() async => !await windowManager.isFullScreen());
        }
        await windowManager.hide();
        quick = false;
        _notify();
        await windowManager.setResizable(true);
        // The screen it returns to may be a smaller one than it left.
        await windowManager.setMinimumSize(
          await minimumWindowOnScreen(bounds: mainBounds),
        );
        await windowManager.setBounds(mainBounds);
        if (_wasMaximized) await windowManager.maximize();
        if (_wasFullscreen) await windowManager.setFullScreen(true);
        if (windowSession != null) windowSession!.suspended = false;
      }
      await windowManager.setSkipTaskbar(false);
      if (await windowManager.isMinimized()) await windowManager.restore();
      if (paths.isEmpty && showHome) onShowHome?.call();
      await _present(null);
      if (paths.isNotEmpty) launches.add(paths);
    } finally {
      _switching = false;
      _notify();
    }
  }

  /// Folio Ajan: from the tray, its shortcut or the palette's button. It
  /// is a program of its own (lifeos_ajan, 22 Kasım 2026); the palette
  /// goes as it opens.
  Future<void> showJarvis({String? activationToken}) async {
    if (_disposed || _quitting) return;
    if (quick && await windowManager.isVisible()) await dismiss();
    await AjanBridge.openAjan(token: activationToken);
  }

  Future<void> dismiss() async {
    if (_switching) return;
    // Nothing drawn from here on: neither the palette while full screen
    // ends, nor, next time the window is shown, as its last frame.
    blank = true;
    _notify();
    await _drawn();
    if (_returnToMain) {
      await showMain(showHome: false);
      return;
    }
    await windowManager.hide();
  }

  Future<void> _close({required bool completely, bool ask = true}) async {
    if (_quitting || _closing) return;
    _closing = true;
    try {
      if (ask && beforeClose != null && !await beforeClose!()) return;
      await windowSession?.save();
      if (!completely && enabled && (trayReady || shortcutReady)) {
        await windowManager.hide();
        return;
      }
      _quitting = true;
      await _global.unregister();
      await _destroyTray();
      await _letGo();
      onQuit?.call();
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } finally {
      _closing = false;
    }
  }

  /// [ask] false: what is not saved was asked about already (an update,
  /// before it put the new Folio in place).
  Future<void> quit({bool ask = true}) => _close(completely: true, ask: ask);

  /// A Mac's ⌘Q, which ends the app without closing its window first:
  /// whether it may, unsaved work asked about as the close button asks, and
  /// what Folio lets go of on quitting let go of. The app then ends itself
  /// (macos/Runner/AppDelegate.swift). Already quitting by its own close
  /// button, it is not asked twice.
  Future<bool> approveQuit() async {
    if (_quitting) return true;
    if (_closing) return false;
    _closing = true;
    try {
      if (beforeClose != null && !await beforeClose!()) return false;
      await windowSession?.save();
      _quitting = true;
      await _global.unregister();
      await _destroyTray();
      await _letGo();
      onQuit?.call();
      return true;
    } finally {
      _closing = false;
    }
  }

  @override
  void onWindowClose() => _close(completely: false);

  @override
  void onWindowBlur() {
    // Keep the palette available while switching applications or OS dialogs.
    // Escape, the close button, or the global shortcut dismiss it explicitly.
  }

  @override
  void onTrayIconMouseDown() => toggleQuick();
  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();
  @override
  void onTrayMenuItemClick(MenuItem menuItem) => _menu(menuItem.key ?? '');

  void _menu(String key) {
    switch (key) {
      case 'search':
        toggleQuick();
      case 'jarvis':
        showJarvis();
      case 'ajan-dinle':
        onAjanWake?.call();
      case 'open':
        showMain();
      case 'quit':
        quit();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    _global.dispose();
    launches.close();
    super.dispose();
  }
}

class CompanionScope extends InheritedNotifier<DesktopCompanion> {
  const CompanionScope({
    super.key,
    required DesktopCompanion super.notifier,
    required super.child,
  });
  static DesktopCompanion? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CompanionScope>()?.notifier;
}
