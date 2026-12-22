import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'update_manifest.dart';
import '../platform/store_package.dart';

/// Looks, now and then, whether a newer Folio has been published, and says
/// so through [available]. It never downloads or installs anything itself:
/// the reader is told, and chooses.
class UpdateCheck {
  UpdateCheck({
    @visibleForTesting Future<String?> Function(Uri address)? fetch,
    @visibleForTesting Future<int> Function()? currentBuild,
    // Where a skipped release was once kept; nothing is skipped now.
    @visibleForTesting Future<File> Function()? settings,
    @visibleForTesting String? platform,
    @visibleForTesting List<int>? key,
  }) : _fetch = fetch ?? _get,
       _currentBuild = currentBuild ?? _installedBuild,
       _platform = platform ?? platformName,
       // A named argument may not begin with an underscore, so `this._key`
       // cannot be one.
       // ignore: prefer_initializing_formals
       _key = key;

  static final instance = UpdateCheck();

  final Future<String?> Function(Uri address) _fetch;
  final Future<int> Function() _currentBuild;
  final String? _platform;
  final List<int>? _key;

  /// The newer release, while there is one the reader has not skipped.
  final available = ValueNotifier<UpdateManifest?>(null);

  /// The newer release still to be installed: kept after "Sonra", for the
  /// settings to offer at their top; gone only when it is skipped.
  final ready = ValueNotifier<UpdateManifest?>(null);

  Timer? _first, _every;

  /// The platform name a manifest is published under; null where Folio is
  /// not distributed from lifeos.com.tr.
  static String? get platformName {
    if (kIsWeb) return null;
    // The Store updates its own package.
    if (runsFromStorePackage) return null;
    if (Platform.isWindows) return 'windows-x64';
    if (Platform.isLinux) return 'linux-x64';
    if (Platform.isAndroid) return 'android';
    if (Platform.isMacOS) return 'macos-universal';
    return null;
  }

  /// Checks a little after start, so opening Folio never waits on it, then
  /// every six hours while it stays open.
  void start() {
    // Under flutter test a pending timer fails the test, and there is no
    // network to ask anyway.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (_platform == null || _first != null) return;
    _first = Timer(const Duration(seconds: 10), () => unawaited(check()));
    _every = Timer.periodic(
      const Duration(hours: 6),
      (_) => unawaited(check()),
    );
  }

  void stop() {
    _first?.cancel();
    _every?.cancel();
    _first = _every = null;
  }

  /// Looks once. Quiet on every failure: no network, nothing published yet,
  /// a manifest that does not verify. None of those is the reader's concern.
  Future<UpdateManifest?> check() async {
    try {
      return await look();
    } catch (e) {
      debugPrint('Güncelleme denetimi: $e');
      return null;
    }
  }

  /// Looks once, for one who asked: null when this is the newest, and an
  /// error when that could not be learned.
  Future<UpdateManifest?> look() async {
    final platform = _platform;
    if (platform == null) return null;
    final text = await _fetch(UpdateManifest.addressFor(platform));
    if (text == null) return null;
    final manifest = await UpdateManifest.verify(
      text,
      platform: platform,
      key: _key,
    );
    final newer = manifest.build > await _currentBuild();
    // Put off, never refused: a newer release is offered at every check.
    available.value = newer ? manifest : null;
    return ready.value = available.value;
  }

  /// Puts the card away until the next check; the settings keep it.
  void later() => available.value = null;

  static Future<int> _installedBuild() async =>
      int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;

  static Future<String?> _get(Uri address) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(address);
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      // Nothing published yet for this platform: not an error.
      if (response.statusCode == HttpStatus.notFound) return null;
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('${response.statusCode}', uri: address);
      }
      return await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
    }
  }
}
