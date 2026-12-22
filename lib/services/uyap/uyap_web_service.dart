import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:path/path.dart' as p;

import '../signing/signed_data.dart';
import '../udf/signature_parser.dart';
import 'tray_recovery.dart';
import 'uyap_enforcement.dart';
import 'uyap_errors.dart';
import 'uyap_pace.dart';
import 'uyap_sent_log.dart';
import 'uyap_case_data.dart';

export 'uyap_case_data.dart';

/// A session for the Avukat Portal. Login signatures are made by the official
/// Adalet E-İmza tray; the UDF signature is a separate operation.
class UyapWebService {
  UyapWebService._()
    : _portal = _avukatPortal,
      _sentLog = (() => UyapSentLog.instance);

  /// For a stand-in that answers without UYAP: screenshots and dialog tests,
  /// and a local server standing in for [portal].
  @visibleForTesting
  UyapWebService.forTesting({Uri? portal, UyapSentLog? sentLog})
    : _portal = portal ?? _avukatPortal,
      _sentLog = (() => sentLog);

  static UyapWebService _instance = UyapWebService._();
  static UyapWebService get instance => _instance;
  @visibleForTesting
  static set instance(UyapWebService service) => _instance = service;
  static final _avukatPortal = Uri.https('avukat.uyap.gov.tr');
  final Uri _portal;
  Uri _at(String path, [Map<String, String>? query]) =>
      _portal.replace(path: path, queryParameters: query);
  String get _origin => _portal.origin;
  static const _tray = 'http://127.0.0.1:5975/api/v1/signature';
  static String _id(Object? value) =>
      (value?.toString() ?? '').replaceAll('"', '').replaceAll("'", '').trim();
  static bool _sameCaseNumber(String value, int year, int number) {
    final match = RegExp(r'(\d{4})\s*/\s*(\d+)').firstMatch(value);
    return match != null &&
        int.tryParse(match.group(1)!) == year &&
        int.tryParse(match.group(2)!) == number;
  }

  /// Case-, dotted-I- and diacritic-insensitive text key. UYAP writes the
  /// same words both ways ("Kaydi" / "Kaydı").
  static String fold(String value) {
    const plain = {'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u'};
    final lower = value
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .toLowerCase()
        .replaceAll('\u0307', '');
    return lower
        .split('')
        .map((c) => plain[c] ?? c)
        .join()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  final _cookies = <String, String>{};
  final _sent = <UyapSendReceipt>[];

  /// Where the sends are kept for the other windows; none for a stand-in.
  final UyapSentLog? Function() _sentLog;
  String _tckn = '';

  /// The TC number of the card the web portal was entered with; empty
  /// when it was not read.
  String get tckn => _tckn;
  HttpClient? _client;
  Future<void> _queue = Future.value();
  Completer<void>? _loginCancel;

  bool get _hasCookie => (_cookies['JSESSIONID'] ?? '').isNotEmpty;

  /// Whether a login has been completed and its session not seen to end.
  bool get connected => _hasCookie && session.value != null;

  /// Who is logged in, how, and since when; null when no one is. Listened
  /// to by everything that shows the connection, so that a session UYAP
  /// ends is seen to end everywhere at once.
  final session = ValueNotifier<UyapSession?>(null);

  /// Documents sent (or possibly sent), newest first: in this app run, and
  /// those [loadSent] brought from the other windows. Independent of the
  /// web session, so a sent document stays tracked across a reconnect.
  List<UyapSendReceipt> get sent => List.unmodifiable(_sent.reversed);

  /// Tracks [receipt], and keeps it for the other windows and the next run.
  void track(UyapSendReceipt receipt) {
    _sent.add(receipt);
    unawaited(_sentLog()?.add(receipt).catchError((Object _) {}));
  }

  /// The sends kept by the other windows, and by an earlier run, added to
  /// [sent].
  Future<void> loadSent() async {
    final log = _sentLog();
    if (log == null) return;
    final known = {for (final r in _sent) r.key};
    final more = [
      for (final r in await log.read())
        if (known.add(r.key)) r,
    ];
    if (more.isEmpty) return;
    _sent
      ..addAll(more)
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  }

  /// The session as it may be kept between runs: its cookies, whose it is
  /// and since when. Null when there is none. Kept only in this computer's
  /// keystore (see `SecretStore`), never in a plain file.
  Map<String, Object?>? exportSession() {
    final s = session.value;
    if (s == null || !_hasCookie) return null;
    return {
      'cookies': Map<String, String>.from(_cookies),
      'tckn': _tckn,
      'user': s.user,
      'since': s.since.toUtc().toIso8601String(),
      'route': s.route.name,
    };
  }

  /// Takes up a session kept from before, if its lifetime has not run out,
  /// and asks UYAP whether it still holds it ([check]): one UYAP ended is
  /// let go of; one UYAP could not be asked about is kept, as [check] does.
  Future<bool> restoreSession(Map<String, Object?> kept) async {
    if (connected) return true;
    final cookies = kept['cookies'];
    final since = DateTime.tryParse('${kept['since'] ?? ''}');
    final route = UyapLoginRoute.values
        .where((r) => r.name == kept['route'])
        .firstOrNull;
    if (cookies is! Map || since == null || route == null) return false;
    final s = UyapSession(
      user: '${kept['user'] ?? ''}',
      since: since,
      route: route,
    );
    if (s.remaining() == Duration.zero) return false;
    _cookies
      ..clear()
      ..addAll({for (final e in cookies.entries) '${e.key}': '${e.value}'});
    if (!_hasCookie) {
      _cookies.clear();
      return false;
    }
    _tckn = '${kept['tckn'] ?? ''}';
    session.value = s;
    return check();
  }

  void disconnect() {
    _cookies.clear();
    _tckn = '';
    _resetTransport();
    session.value = null;
  }

  /// Drops a possibly half-open connection but keeps the session cookies, so
  /// the outcome of an uncertain send can still be checked without a new login.
  void _resetTransport() {
    _client?.close(force: true);
    _client = null;
  }

  void cancelConnect() {
    final cancel = _loginCancel;
    if (cancel != null && !cancel.isCompleted) cancel.complete();
    disconnect();
  }

  /// The card certificate Adalet E-İmza offers: a valid one first, else any
  /// with an identifier; null when its readers show none.
  Future<Map?> _trayCertificate(Completer<void> cancel) async {
    final certificates = await _loginWait(
      _http.getUrl(Uri.parse('$_tray/getCertificates')),
      cancel,
      const Duration(seconds: 25),
      'Sertifika sorgusu',
    );
    certificates.headers.set('Accept', 'application/json');
    final certResponse = await _loginWait(
      certificates.close(),
      cancel,
      const Duration(seconds: 30),
      'Sertifika sorgusu',
    );
    if (certResponse.statusCode != 200) {
      throw StateError('Adalet E-İmza uygulamasına ulaşılamadı.');
    }
    final certJson = jsonDecode(
      await _loginWait(
        _body(certResponse),
        cancel,
        const Duration(seconds: 30),
        'Sertifika yanıtı',
      ),
    );
    Map? selectedCertificate;
    Map? fallbackCertificate;
    if (certJson is Map && certJson['data'] is List) {
      for (final terminal in certJson['data'] as List) {
        if (terminal is! Map || terminal['certificates'] is! List) continue;
        for (final certificate in terminal['certificates'] as List) {
          if (certificate is Map &&
              certificate['certificateId'] is String &&
              (certificate['certificateId'] as String).isNotEmpty) {
            fallbackCertificate ??= certificate;
            if (certificate['valid'] == true) {
              selectedCertificate = certificate;
              break;
            }
          }
        }
        if (selectedCertificate != null) break;
      }
    }
    return selectedCertificate ?? fallbackCertificate;
  }

  Future<T> _loginWait<T>(
    Future<T> work,
    Completer<void> cancel,
    Duration limit,
    String stage,
  ) async {
    try {
      return await Future.any<T>([
        work,
        cancel.future.then<T>((_) => throw StateError('Giriş iptal edildi.')),
      ]).timeout(limit);
    } on TimeoutException {
      disconnect();
      throw StateError(
        '$stage yanıt vermedi. Adalet E-İmza uygulamasını yeniden başlatıp tekrar deneyin.',
      );
    }
  }

  HttpClient get _http =>
      _client ??= (HttpClient()
        ..connectionTimeout = const Duration(seconds: 25));

  Future<T> _serial<T>(Future<T> Function() operation) async {
    // A sync waits out UYAP's failing before its turn here, not inside it:
    // asleep in this line it would hold the lawyer's own requests too.
    await UyapPace.instance.cooled();
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    await previous;
    try {
      // Holding this line: a sync's request in it does not sleep out UYAP's
      // failing here (UyapPace.holding).
      return await UyapPace.holding(operation);
    } finally {
      done.complete();
    }
  }

  void _putCookies(HttpClientRequest request) {
    if (_cookies.isNotEmpty) {
      request.headers.set(
        'Cookie',
        _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
      );
    }
  }

  void _takeCookies(HttpClientResponse response) {
    for (final cookie in response.cookies) {
      _cookies[cookie.name] = cookie.value;
    }
  }

  Future<String> _body(
    HttpClientResponse response, {
    Duration timeout = const Duration(seconds: 30),
  }) => response.transform(utf8.decoder).join().timeout(timeout);

  /// The same fixed 123-byte login challenge observed in the old project.
  static final Uint8List loginContent = Uint8List.fromList(
    utf8.encode(
      'Adalet Bakanlığı Bilgi İşlem Genel Müdürlüğü tarafından geliştirilen '
      'uygulamaya e-imza giriş yapmak istiyorum.',
    ),
  );

  Future<String> connect(
    String pin, {
    void Function(String stage)? onProgress,
  }) => _serial(() async {
    if (!(Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      throw UnsupportedError('UYAP web bağlantısı masaüstünde kullanılabilir.');
    }
    disconnect();
    final cancel = Completer<void>();
    _loginCancel = cancel;
    try {
      // The Adalet E-İmza already running is asked first; it is restarted
      // only when it does not answer in time or reads no card, as on
      // Windows: a login need not wait for a fresh one.
      Map? certificate;
      if (Platform.isLinux) {
        onProgress?.call('Kart ve sertifika okunuyor');
        try {
          certificate = await _trayCertificate(cancel)
              .timeout(const Duration(seconds: 12));
        } on Object {
          if (cancel.isCompleted) rethrow;
          certificate = null;
        }
      }
      if (certificate?['certificateId']?.toString().isNotEmpty != true) {
        onProgress?.call('Adalet E-İmza güvenli oturumu hazırlanıyor');
        await _loginWait(
          TrayRecovery.prepare(),
          cancel,
          const Duration(seconds: 90),
          'Adalet E-İmza hazırlığı',
        );
        onProgress?.call('Kart ve sertifika okunuyor');
        certificate = await _trayCertificate(cancel);
      }
      if (certificate == null && await TrayRecovery.restartOnWindows()) {
        onProgress?.call('Adalet E-İmza kart okuyucuları yeniden tarıyor');
        certificate = await _trayCertificate(cancel);
      }
      final certificateId = certificate?['certificateId']?.toString() ?? '';
      if (certificateId.isEmpty) {
        throw StateError(
          'İmza sertifikası bulunamadı. Kartın okuyucuda takılı olduğundan '
          'emin olun.',
        );
      }
      final tc = certificate?['subjectSerial']?.toString().trim() ?? '';
      _tckn = RegExp(r'^\d{11}$').hasMatch(tc) ? tc : '';

      onProgress?.call('Giriş imzası Adalet E-İmza ile oluşturuluyor');
      final sign = await _loginWait(
        _http.postUrl(Uri.parse('$_tray/sign')),
        cancel,
        const Duration(seconds: 25),
        'İmza bağlantısı',
      );
      sign.headers.contentType = ContentType.json;
      sign.headers.set('Accept', 'application/json');
      sign.add(
        utf8.encode(
          jsonEncode({
            'certificateId': certificateId,
            'password': pin,
            'content': base64Encode(loginContent),
          }),
        ),
      );
      final signResponse = await _loginWait(
        sign.close(),
        cancel,
        const Duration(seconds: 90),
        'Adalet E-İmza imza isteği',
      );
      if (signResponse.statusCode != 200) {
        throw StateError('Tray imzası alınamadı.');
      }
      final signed = jsonDecode(
        await _loginWait(
          _body(signResponse, timeout: const Duration(seconds: 90)),
          cancel,
          const Duration(seconds: 90),
          'İmza yanıtı',
        ),
      );
      if (signed is! Map ||
          signed['metadata'] is! Map ||
          signed['metadata']['STATUS'] != 'SUCCESS' ||
          signed['data'] is! Map) {
        final message = signed is Map && signed['metadata'] is Map
            ? signed['metadata']['MESSAGE']?.toString() ?? ''
            : '';
        throw StateError(
          message.isEmpty
              ? 'Adalet E-İmza giriş imzasını reddetti.'
              : 'Adalet E-İmza: $message',
        );
      }
      final signature = signed['data']['signedData']?.toString() ?? '';
      final txId = signed['data']['txId']?.toString() ?? '';
      if (signature.isEmpty || txId.isEmpty) {
        throw StateError('Tray yanıtı eksik.');
      }

      onProgress?.call('UYAP web oturumu açılıyor');
      try {
        final root = await _loginWait(
          _http.getUrl(_at('/giris')),
          cancel,
          const Duration(seconds: 30),
          'UYAP giriş sayfası',
        );
        root.headers.set('Accept', 'text/html,application/xhtml+xml,*/*');
        final rootResponse = await _loginWait(
          root.close(),
          cancel,
          const Duration(seconds: 30),
          'UYAP giriş sayfası',
        );
        _takeCookies(rootResponse);
        await rootResponse.drain<void>();
      } catch (_) {
        // The web1 step can establish its own session cookie.
        if (cancel.isCompleted) throw StateError('Giriş iptal edildi.');
      }

      final web = await _loginWait(
        _http.getUrl(_at('/web1.uyap', {'signature': signature, 'txId': txId})),
        cancel,
        const Duration(seconds: 30),
        'UYAP imza doğrulaması',
      );
      web.followRedirects = false;
      web.headers.set('Accept', 'application/json, text/plain, */*');
      web.headers.set('Cache-Control', 'no-cache');
      web.headers.set('Referer', '$_origin/giris');
      _putCookies(web);
      final webResponse = await _loginWait(
        web.close(),
        cancel,
        const Duration(seconds: 30),
        'UYAP imza doğrulaması',
      );
      _takeCookies(webResponse);
      final webBody = await _loginWait(
        _body(webResponse),
        cancel,
        const Duration(seconds: 30),
        'UYAP imza doğrulaması',
      );
      if (webResponse.statusCode != 200 ||
          (jsonDecode(webBody) as Map?)?['success'] != true) {
        throw StateError('UYAP giriş imzasını doğrulamadı.');
      }

      final login = await _loginWait(
        _http.postUrl(_at('/login.uyap')),
        cancel,
        const Duration(seconds: 30),
        'UYAP oturumu',
      );
      login.followRedirects = false;
      login.headers.contentType = ContentType.json;
      login.headers.set('Accept', 'application/json, text/plain, */*');
      login.headers.set('Referer', '$_origin/giris');
      _putCookies(login);
      login.add(utf8.encode('{}'));
      final loginResponse = await _loginWait(
        login.close(),
        cancel,
        const Duration(seconds: 30),
        'UYAP oturumu',
      );
      _takeCookies(loginResponse);
      await loginResponse.drain<void>();
      if (loginResponse.statusCode < 200 ||
          loginResponse.statusCode >= 300 ||
          !_hasCookie) {
        throw StateError('UYAP web oturumu açılamadı.');
      }

      onProgress?.call('Oturum ve kullanıcı bilgileri doğrulanıyor');
      final user = await _loginWait(
        _post('/kullanici_bilgileri.uyap', {}),
        cancel,
        const Duration(seconds: 35),
        'Kullanıcı doğrulaması',
      );
      if (user is! Map ||
          user['fmty'] == 'error' ||
          (user['adi']?.toString().trim().isEmpty ?? true)) {
        throw StateError('UYAP web oturumu doğrulanamadı.');
      }
      final name = '${user['adi']} ${user['soyadi'] ?? user['soyad'] ?? ''}'
          .trim();
      session.value = UyapSession(
        user: name,
        since: DateTime.now(),
        route: UyapLoginRoute.tray,
      );
      return name;
    } catch (_) {
      disconnect();
      rethrow;
    } finally {
      if (identical(_loginCancel, cancel)) _loginCancel = null;
    }
  });

  /// Where e-Devlet sends the lawyer back, with the code UYAP logs in by.
  static const edevletReturn = 'https://avukat.uyap.gov.tr/login.uyap';
  static const _edevletClient = '27e1dfc0-8536-11e4-b4a9-0800200c9a66';

  /// Opens a portal session and asks it for the state e-Devlet is to be
  /// given: the first half of a login through e-Devlet, by mobile signature
  /// or e-signature there. The page to show is in what comes back; the code
  /// it ends with goes to [finishEdevlet].
  Future<EdevletLogin> beginEdevlet(EdevletMethod method) => _serial(() async {
    // Everywhere: a phone shows e-Devlet in its own web view. Only the
    // Adalet E-İmza login ([connect]) needs a computer's card reader.
    disconnect();
    try {
      final start = await _http
          .getUrl(
            _at('/portal_baslangic.uyap', {
              'param': 'user',
              'value': 'a',
              'login_type': method.portal,
            }),
          )
          .timeout(const Duration(seconds: 30));
      start.headers.set('Accept', 'text/html,application/xhtml+xml,*/*');
      final started = await start.close().timeout(const Duration(seconds: 30));
      _takeCookies(started);
      await started.drain<void>();
      if (!_hasCookie) throw StateError('UYAP giriş için oturum açmadı.');
      final info = await _getJson('/kullanici_bilgileri.uyap', {
        'edevleturlparams': 'y',
      });
      // The portal's own number, 0 with a mobile signature: a state of 0 is
      // a state, not a missing one.
      final random = info is Map ? info['random'] : null;
      final state = '${random ?? ''}';
      if (!RegExp(r'^\d{1,32}$').hasMatch(state)) {
        throw StateError('UYAP giriş anahtarı vermedi.');
      }
      return EdevletLogin(
        method: method,
        state: state,
        page: Uri.https(
          'giris.turkiye.gov.tr',
          '/OAuth2AuthorizationServer/AuthorizationController',
          {
            'response_type': 'code',
            'scope': 'Kimlik-Dogrula',
            'redirect_uri': edevletReturn,
            'client_id': _edevletClient,
            'state': state,
            'loginTypeIndex': method.edevlet,
          },
        ),
      );
    } catch (_) {
      disconnect();
      rethrow;
    }
  });

  /// Completes [login] with the [code] e-Devlet returned: it goes to UYAP
  /// with the very session [beginEdevlet] opened, which the state is bound
  /// to. Only the level UYAP then reports says the login took.
  Future<String> finishEdevlet(EdevletLogin login, String code) =>
      _serial(() async {
        try {
          if (!_hasCookie) {
            throw StateError('UYAP oturumu kayboldu; yeniden deneyin.');
          }
          final request = await _http
              .getUrl(_at('/login.uyap', {'code': code, 'state': login.state}))
              .timeout(const Duration(seconds: 30));
          request.followRedirects = false;
          request.headers.set('Accept', 'text/html,application/json,*/*');
          request.headers.set('Referer', 'https://giris.turkiye.gov.tr/');
          _putCookies(request);
          final response = await request.close().timeout(
            const Duration(seconds: 30),
          );
          _takeCookies(response);
          await response.drain<void>();
          if (await _level() < 1) {
            throw StateError(
              'e-Devlet onayı UYAP’ta oturum açmadı. Yeniden deneyin.',
            );
          }
          var name = '';
          try {
            final user = await _post('/kullanici_bilgileri.uyap', {});
            if (user is Map) {
              name =
                  '${user['adi'] ?? ''} '
                          '${user['soyadi'] ?? user['soyad'] ?? ''}'
                      .trim();
            }
          } catch (_) {
            // The name is for showing; the level has already said yes.
          }
          if (name.isEmpty) name = 'UYAP kullanıcısı';
          session.value = UyapSession(
            user: name,
            since: DateTime.now(),
            route: login.method == EdevletMethod.mobile
                ? UyapLoginRoute.mobile
                : UyapLoginRoute.eSignature,
          );
          return name;
        } catch (_) {
          disconnect();
          rethrow;
        }
      });

  /// Whether the session is still alive, asked of UYAP. One that is not is
  /// let go of here, and everything showing it hears so.
  Future<bool> check() => _serial(() async {
    if (!_hasCookie || session.value == null) return false;
    try {
      if (await _level() >= 1) return true;
    } on SocketException {
      // Unreachable is not ended: the session may well still be there.
      return true;
    } on TimeoutException {
      return true;
    } on HttpException {
      return true;
    } on HandshakeException {
      return true;
    } on _PortalDown {
      // UYAP at work on itself, or too busy: the session is not over.
      return true;
    } catch (_) {
      // Answered, and not with a session.
    }
    disconnect();
    return false;
  });

  Future<int> _level() async {
    final info = await _getJson('/kullanici_bilgileri.uyap', {
      'edevleturlparams': 'y',
    });
    return info is Map ? int.tryParse('${info['level'] ?? ''}') ?? 0 : 0;
  }

  /// Told when one request was answered oddly but the session is alive.
  static const odd =
      'UYAP bu isteğe beklenmeyen bir yanıt verdi; oturumunuz açık. Biraz '
      'sonra yeniden deneyin.';

  /// What the web session did, a line each (uyap-senkron.log).
  static void Function(String line)? log;

  /// A request answered by a redirect, a 401 or a page where JSON was
  /// awaited: the session over, or UYAP stumbling on this one request
  /// (busy, or an error page of its own). Asked of UYAP itself before the
  /// session is let go of: one odd answer used to end it (16 Kasım 2026).
  /// True when it is over, and then it is let go of.
  Future<bool> _sessionEnded(String path, int status) async {
    final what = status == 200 ? 'bir sayfa' : 'HTTP $status';
    try {
      final info = await _getJsonNow('/kullanici_bilgileri.uyap', {
        'edevleturlparams': 'y',
      });
      final level = info is Map
          ? int.tryParse('${info['level'] ?? ''}') ?? 0
          : 0;
      if (level >= 1) {
        log?.call(
          'UYAP Web: $path isteğine $what geldi; oturum açık, bağlantı '
          'korunuyor',
        );
        return false;
      }
    } on SocketException {
      log?.call(
        'UYAP Web: $path isteğine $what geldi; UYAP’a ulaşılamadı, '
        'bağlantı korunuyor',
      );
      return false;
    } on TimeoutException {
      log?.call(
        'UYAP Web: $path isteğine $what geldi; UYAP cevap vermedi, '
        'bağlantı korunuyor',
      );
      return false;
    } on _PortalDown {
      log?.call(
        'UYAP Web: $path isteğine $what geldi; UYAP meşgul, '
        'bağlantı korunuyor',
      );
      return false;
    } catch (_) {
      // Answered, and not with a session.
    }
    log?.call('UYAP Web: $path isteğine $what geldi; oturum kapanmış');
    disconnect();
    return true;
  }

  /// A GET the portal answers in JSON (as text/json), in its turn
  /// ([UyapPace]).
  Future<dynamic> _getJson(String path, Map<String, String> query) => UyapPace
      .instance
      .run(() => _getJsonNow(path, query), isUyapFault: _fault);

  /// Whether [e] is the portal not answering as it should, which slows the
  /// syncs ([UyapPace]).
  static bool _fault(Object e) =>
      UyapPace.fault(e) || RegExp(r'HTTP (429|5\d\d)').hasMatch('$e');

  Future<dynamic> _getJsonNow(String path, Map<String, String> query) async {
    final request = await _http
        .getUrl(_at(path, query))
        .timeout(const Duration(seconds: 30));
    request.followRedirects = false;
    request.headers.set('Accept', 'application/json, text/plain, */*');
    request.headers.set('Referer', '$_origin/');
    _putCookies(request);
    final response = await request.close().timeout(const Duration(seconds: 30));
    _takeCookies(response);
    final data = await _body(response);
    if (_down(response.statusCode)) throw _PortalDown(response.statusCode);
    if (response.statusCode != 200 || data.trimLeft().startsWith('<')) {
      throw StateError('UYAP beklenmeyen bir yanıt verdi.');
    }
    return data.trim().isEmpty || data.trim() == 'null'
        ? null
        : jsonDecode(data);
  }

  Future<dynamic> _post(String path, Map<String, Object?> body) =>
      UyapPace.instance.run(() => _postNow(path, body), isUyapFault: _fault);

  Future<dynamic> _postNow(String path, Map<String, Object?> body) async {
    if (!_hasCookie) throw StateError('UYAP web oturumu açık değil.');
    final request = await _http.postUrl(_at(path));
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.headers.set('Accept', 'application/json, text/plain, */*');
    request.headers.set('Referer', '$_origin/giris');
    _putCookies(request);
    request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close().timeout(const Duration(seconds: 30));
    _takeCookies(response);
    final data = await _body(response);
    // A maintenance page or a busy server is HTML too: not the session over.
    if (_down(response.statusCode)) throw _PortalDown(response.statusCode);
    if (response.statusCode == 302 ||
        response.statusCode == 401 ||
        data.trimLeft().startsWith('<')) {
      if (await _sessionEnded(path, response.statusCode)) {
        throw StateError('UYAP oturumu sona erdi. Yeniden bağlanın.');
      }
      throw StateError(odd);
    }
    if (response.statusCode != 200) {
      throw StateError(uyapStatus('UYAP Web', response.statusCode));
    }
    final parsed = jsonDecode(data);
    if (parsed is Map &&
        (parsed.containsKey('errorCode') || parsed['fmty'] == 'error')) {
      throw StateError(
        uyapRefused(
          'UYAP Web',
          '${parsed['error'] ?? parsed['message'] ?? parsed['errorCode']}',
        ),
      );
    }
    return parsed;
  }

  /// Yargıtay and Danıştay: a case there is found by its chamber, among the
  /// chambers the lawyer has a case in, not by kind of court and court.
  static const highCourts = {'yargitay': 'Yargıtay', 'danistay': 'Danıştay'};
  static bool isHighCourt(String jurisdiction) =>
      highCourts.containsKey(jurisdiction);

  /// The chambers of [jurisdiction] where the lawyer has a case, each
  /// labelled with how many, as "2. Hukuk Dairesi (3)".
  Future<List<UyapOption>> chambers(String jurisdiction) => _serial(() async {
    final data = await _post(
      jurisdiction == 'danistay'
          ? '/avukatDanistayDaireSorgula.ajx'
          : '/getYargitayDaireleri.ajx',
      {},
    );
    return [
      for (final item in data is List ? data : const [])
        if (item is Map && item['birimDVO'] is Map)
          UyapOption(
            _id((item['birimDVO'] as Map)['birimId']),
            (item['birimAdiVeDosyaSayisi'] ??
                    (item['birimDVO'] as Map)['birimAdi'] ??
                    '')
                .toString(),
          ),
    ].where((e) => e.id.isNotEmpty).toList();
  });

  /// Every case of the lawyer's in [chamber]: the high courts answer with
  /// the whole chamber, never by year or number.
  Future<List<UyapCase>> chamberCases(
    String jurisdiction,
    UyapOption chamber,
  ) => _serial(() async {
    final danistay = jurisdiction == 'danistay';
    final data = await _post(
      danistay
          ? '/avukatDanistayDosyaSorgula.ajx'
          : '/getYargitayDosyalar_brd.ajx',
      {danistay ? 'danistayDairesi' : 'yargitayDairesi': chamber.id},
    );
    final rows = data is Map ? data['value'] : data;
    final name = highCourts[jurisdiction]!;
    String court(String unit) {
      final label = unit.isEmpty
          ? chamber.label.replaceFirst(RegExp(r'\s*\(\d+\)\s*$'), '')
          : unit;
      return label.contains(name) ? label : '$name $label';
    }

    final out = <UyapCase>[];
    for (final item in rows is List ? rows : const []) {
      if (item is! Map) continue;
      final inner = item['yargitaySorguDosyaDetayDVO'];
      final row = inner is Map ? inner : item;
      final unit = row['birimDVO'] ?? row['birimDvo'];
      final number =
          [
                row['esasNo'],
                row['dosyaNo'],
                row['teblignameNo'],
                row['savcilikEsasNo'],
              ]
              .map((v) => (v ?? '').toString().trim())
              .firstWhere((v) => v.isNotEmpty, orElse: () => '');
      final id = _id(row['dosyaId']);
      if (id.isEmpty || number.isEmpty) continue;
      final unitName =
          (row['birimAdi'] ?? (unit is Map ? unit['birimAdi'] : null) ?? '')
              .toString()
              .trim();
      out.add(
        UyapCase(
          id,
          number,
          chamber.id,
          court(unitName),
          listing: UyapCaseListing.highCourt(row),
        ),
      );
    }
    return out;
  });

  Future<List<UyapOption>> courtTypes(String jurisdiction) => _serial(() async {
    final data = await _post('/yargiBirimleriSorgula_brd.ajx', {
      'yargiTuru': jurisdiction,
    });
    return [
      for (final item in data is List ? data : const [])
        if (item is Map)
          UyapOption(
            item['tablo']?.toString() ?? '',
            item['kod']?.toString() ?? '',
          ),
    ].where((e) => e.id.isNotEmpty).toList();
  });

  Future<List<UyapOption>> courts(
    String jurisdiction,
    String courtType, {
    bool closed = false,
  }) => _serial(() async {
    final data = await _post('/avukat_mahkemeleri_sorgula.ajx', {
      'yargiTuru': jurisdiction,
      'yargiBirimi': courtType,
      'dosyaKapaliMi': closed,
    });
    return [
      for (final item in data is List ? data : const [])
        if (item is Map)
          UyapOption(_id(item['birimId']), item['birimAdi']?.toString() ?? ''),
    ].where((e) => e.id.isNotEmpty).toList();
  });

  Future<List<UyapCase>> cases({
    required String jurisdiction,
    required String courtType,
    required UyapOption court,
    int? year,
    int? number,
    bool closed = false,
    int pageNumber = 1,
  }) async => (await casePage(
    jurisdiction: jurisdiction,
    courtType: courtType,
    court: court,
    year: year,
    number: number,
    closed: closed,
    pageNumber: pageNumber,
  )).cases;

  /// The rows a page holds at most ([cases], [casePage],
  /// [prosecutorCases]).
  static const pageSize = 500;

  /// A page of [court]'s cases: [UyapCasePage.rows] says how many came
  /// before they were sifted, so that a reading knows whether a next page
  /// is there.
  Future<UyapCasePage> casePage({
    required String jurisdiction,
    required String courtType,
    required UyapOption court,
    int? year,
    int? number,
    bool closed = false,
    int pageNumber = 1,
  }) => _serial(() async {
    // With no court, every court of the kind at once (as banaozel reads
    // the portfolio): one list a kind, not one a court.
    final every = court.id.isEmpty;
    final filters = <String, Object?>{
      'dosyaDurumKod': closed ? 1 : 0,
      'pageSize': 500,
      'pageNumber': pageNumber,
      'birimTuru2': courtType,
      'birimTuru3': jurisdiction,
      if (!every) 'birimId': court.id,
    };
    if (year != null) filters['dosyaYil'] = year;
    if (number != null) filters['dosyaSira'] = number;
    final data = await _post('/search_phrase_detayli.ajx', filters);
    final rows = data is List && data.isNotEmpty && data.first is List
        ? data.first as List
        : const [];
    final cases =
        [
              for (final row in rows)
                if (row is Map && (row['dosyaId']?.toString() ?? '').isNotEmpty)
                  UyapCase(
                    _id(row['dosyaId']),
                    row['dosyaNo']?.toString() ?? '',
                    _id(row['birimId'] ?? court.id),
                    row['birimAdi']?.toString() ?? court.label,
                    listing: UyapCaseListing.fromJson(row),
                  ),
            ]
            .where(
              (e) =>
                  (year == null ||
                      number == null ||
                      _sameCaseNumber(e.number, year, number)) &&
                  (every || e.courtId == court.id),
            )
            .toList();
    return UyapCasePage(cases, rows.length, _total(data));
  });

  /// The total a list answer `[[rows], total]` gives; null when none.
  static int? _total(Object? data) => data is List && data.length > 1
      ? int.tryParse('${data[1]}'.trim())
      : null;

  /// The prosecutors' offices (Cumhuriyet Başsavcılığı) list their
  /// investigations by province, not by court kind: the provinces first.
  Future<List<UyapOption>> provinces() => _serial(() async {
    final data = await _post('/illeri_getirJSON.ajx', {});
    return [
      for (final item in data is List ? data : const [])
        if (item is Map && '${item['il'] ?? ''}'.trim().isNotEmpty)
          UyapOption('${item['il']}'.trim(), '${item['ad'] ?? ''}'.trim()),
    ];
  });

  /// [province]'s prosecutors' offices.
  Future<List<UyapOption>> prosecutorOffices(String province) =>
      _serial(() async {
        final data = await _post('/cbs_birim_sorgula.ajx', {
          'ilKodu': int.tryParse(province) ?? province,
        });
        return [
          for (final item in data is List ? data : const [])
            if (item is Map)
              UyapOption(
                _id(item['birimId']),
                item['birimAdi']?.toString().trim() ?? '',
              ),
        ].where((e) => e.id.isNotEmpty).toList();
      });

  /// The yargı türü the prosecutors' offices are asked under.
  static const prosecution = '3';

  /// A page of [office]'s investigations, open or [closed]: both are to be
  /// asked, for most are closed.
  Future<UyapCasePage> prosecutorCases(
    UyapOption office, {
    bool closed = false,
    int pageNumber = 1,
  }) => _serial(() async {
    final data = await _post('/avukat_dosya_sorgula_cbs_brd.ajx', {
      'dosyaDurumKod': closed ? 1 : 0,
      'pageSize': pageSize,
      'pageNumber': pageNumber,
      'birimId': '',
      'birimTuru2': office.id,
      'birimTuru3': prosecution,
    });
    final rows = data is List && data.isNotEmpty && data.first is List
        ? data.first as List
        : const [];
    return UyapCasePage(
      [
        for (final row in rows)
          if (row is Map && (row['dosyaId']?.toString() ?? '').isNotEmpty)
            UyapCase(
              _id(row['dosyaId']),
              row['dosyaNo']?.toString() ?? '',
              _id(row['birimId'] ?? office.id),
              row['birimAdi']?.toString() ?? office.label,
              listing: UyapCaseListing.fromJson(row),
            ),
      ],
      rows.length,
      _total(data),
    );
  });

  Future<List<UyapDocumentType>> documentTypes(UyapCase target) =>
      _serial(() async {
        final data = await _post('/dosya_gonderilecek_evrak_listesi_brd.ajx', {
          'dosyaId': target.id,
        });
        final flat = <dynamic>[];
        if (data is List) {
          for (final item in data) {
            if (item is List) {
              flat.addAll(item);
            } else {
              flat.add(item);
            }
          }
        }
        return [
          for (final item in flat)
            if (item is Map && (item['turKodu'] ?? item['tur']) != null)
              UyapDocumentType.fromMap(item),
        ].toList();
      });

  /// The document kinds UYAP takes a fee or stamp for on [target]
  /// (`odeme_alinacak_evrak_listesi.ajx`): the portal's own client asks it
  /// beside the kinds and moves to its payment form for these. Folio pays
  /// nothing, so they are not sent from here (17 Kasım 2026; banaozel
  /// 5d7f5e0e). Throws when UYAP does not say: no kind can then be taken
  /// for free.
  Future<Set<String>> paidDocumentCodes(UyapCase target) =>
      _serial(() => _paidCodesNow(target));

  Future<Set<String>> _paidCodesNow(UyapCase target) async {
    final data = await _post('/odeme_alinacak_evrak_listesi.ajx', {
      'dosyaId': target.id,
    });
    if (data is! List) {
      throw StateError(
        'UYAP’tan harç gerektiren evrak türleri okunamadı; gönderim '
        'yapılmadı.',
      );
    }
    return paidCodesOf(data);
  }

  /// The codes in UYAP's answer: a flat list of codes, as the portal's
  /// client reads it (`odemeAlinacakEvrakListesi.includes(e.tur)`), a list
  /// within it, or records with `turKodu` / `tur`.
  static Set<String> paidCodesOf(Object? data) {
    final codes = <String>{};
    final pending = <Object?>[data];
    while (pending.isNotEmpty) {
      final item = pending.removeLast();
      if (item is List) {
        pending.addAll(item);
      } else if (item is Map) {
        final code = '${item['turKodu'] ?? item['tur'] ?? ''}'.trim();
        if (code.isNotEmpty) codes.add(code);
      } else if (item != null && '$item'.trim().isNotEmpty) {
        codes.add('$item'.trim());
      }
    }
    return codes;
  }

  Future<List<UyapParty>> parties(UyapCase target) => _serial(() async {
    final data = await _post('/dosya_taraf_bilgileri_brd.ajx', {
      'dosyaId': target.id,
    });
    if (data is! List || data.any((e) => e is! Map)) {
      throw const FormatException('UYAP taraf bilgileri okunamadı.');
    }
    final parties = [for (final row in data) UyapParty.fromMap(row as Map)];
    if (parties.isEmpty || parties.any((e) => e.name.isEmpty)) {
      throw StateError('Hedef dosyanın taraf bilgileri doğrulanamadı.');
    }
    return parties;
  });

  /// Read-only portal "İşlemlerim" query. The in-memory web session is reused
  /// until UYAP expires it; neither PIN nor cookies are persisted to disk.
  Future<List<UyapOperation>> operations({
    required DateTime from,
    required DateTime to,
  }) => _serial(() async {
    String date(DateTime value) => '${value.day}.${value.month}.${value.year}';
    final filters = <String, Object?>{
      'islemTuru': null,
      'isEmirNo': null,
      'baslangicTarihi': date(from),
      'bitisTarihi': date(to),
    };
    if (_tckn.isNotEmpty) filters['tcKimlikNo'] = _tckn;
    final data = await _post('/uyap_islem_sorgula.ajx', filters);
    if (data is! List || data.any((e) => e is! Map)) {
      throw const FormatException(
        'UYAP işlem sorgusu beklenmeyen yanıt döndürdü.',
      );
    }
    return [for (final row in data) UyapOperation.fromMap(row as Map)];
  });

  /// Bytes of an operation's document (PDF, UDF or TIFF). The handles come
  /// from the same "İşlemlerim" response and expire after a while; UYAP then
  /// answers with a JSON error instead of the document.
  Future<Uint8List> documentBytes(UyapOperation operation) => _serial(() async {
    if (!connected) throw StateError('UYAP web oturumu açık değil.');
    if (operation.documentId.isEmpty || operation.caseId.isEmpty) {
      throw StateError('Bu işlem kaydında evrak bilgisi yok.');
    }
    return _viewDocument(operation.documentId, operation.caseId);
  });

  /// What UYAP lets be seen of [target], and what kind of case it is.
  /// An answer that cannot be read lets everything be asked for.
  Future<UyapCasePermissions> permissions(UyapCase target) => _serial(() async {
    try {
      return UyapCasePermissions.fromJson(
        await _post('/dosya_islem_turleri_sorgula_brd.ajx', {
          'dosyaId': target.id,
        }),
      );
    } on FormatException {
      return const UyapCasePermissions(null, null);
    }
  });

  /// The fees, collections and payments out of [target]. Asked with the
  /// kind of case: the portal will not answer without it.
  Future<UyapCaseMoney> caseMoney(UyapCase target, int typeCode) =>
      _serial(() async {
        return UyapCaseMoney.fromJson(
          await _post('/dosya_tahsilat_reddiyat_bilgileri_brd.ajx', {
            'dosyaId': target.id,
            'dosyaTurKod': typeCode,
          }),
        );
      });

  /// An enforcement file's account, line by line as the portal's account
  /// page shows it. Asks no quota.
  Future<List<UyapAccountLine>> accountLines(UyapCase target) =>
      _serial(() async {
        return UyapEnforcement.linesFromJson(
          await _post('/dosya_hesap_bilgileri.ajx', {'dosyaId': target.id}),
        );
      });

  /// An enforcement file's debtors. Asks no quota: the queries on a debtor
  /// (vehicle, land, bank…) are paid for and are not asked here.
  Future<List<UyapDebtor>> debtors(UyapCase target) => _serial(() async {
    return UyapEnforcement.debtorsFromJson(
      await _post('/dosya_borclu_list.ajx', {'dosyaId': target.id}),
    );
  });

  /// The particulars of [target]: its kind, where it stands, and the days
  /// set for a hearing, an inspection or a preliminary examination.
  /// The lawyer's hearings from [from] to [to], both days included, as the
  /// portal gives them. The portal refuses more than 30 days at once and
  /// wants the dates unpadded ("1.10.2026"); the caller splits the range
  /// (`HearingSync`).
  Future<List<Map<String, Object?>>> hearingRows(DateTime from, DateTime to) =>
      _serial(() async {
        String day(DateTime d) => '${d.day}.${d.month}.${d.year}';
        final data = await _post('/avukat_durusma_sorgula_brd.ajx', {
          'baslangicTarihi': day(from),
          'bitisTarihi': day(to),
        });
        // None is an empty list or nothing at all; anything else is not an
        // answer, and must not read as "no hearings".
        if (data is! List &&
            data != null &&
            '$data'.trim().isNotEmpty &&
            !(data is Map && data.isEmpty)) {
          throw StateError('UYAP duruşma listesini beklenmeyen biçimde verdi.');
        }
        return [
          if (data is List)
            for (final row in data)
              if (row is Map) Map<String, Object?>.from(row),
        ];
      });

  /// The lawyer's UYAP notifications sent from [from] to [to], with their
  /// bodies. Unlike the hearings', its dates are padded ("01.10.2026").
  Future<List<Map<String, Object?>>> noticeRows(DateTime from, DateTime to) =>
      _serial(() async {
        String two(int n) => n.toString().padLeft(2, '0');
        String day(DateTime d) => '${two(d.day)}.${two(d.month)}.${d.year}';
        final data = await _post('/get_kullanici_tum_bildirimleri.ajx', {
          'baslangicTarihi': day(from),
          'bitisTarihi': day(to),
        });
        return [
          if (data is List)
            for (final row in data)
              if (row is Map) Map<String, Object?>.from(row),
        ];
      });

  Future<UyapCaseDetails> caseDetails(UyapCase target) => _serial(() async {
    final data = await _post('/dosyaAyrintiBilgileri_brd.ajx', {
      'dosyaId': target.id,
    });
    return UyapCaseDetails.fromJson(data);
  });

  /// Every document of [target] and of the cases tied to it, page by page,
  /// each with the key it keeps from one session to the next. A page that
  /// repeats, a count that changes on the way or a page that comes back
  /// empty stops it: half a list is never handed back as the whole.
  Future<UyapCaseDocuments> caseDocuments(
    UyapCase target, {
    void Function(int page, int pages)? onPage,
  }) => _serial(() async {
    final pages = <UyapDocumentPage>[];
    final seen = <String>{};
    var total = 1;
    for (var number = 1; number <= total; number++) {
      onPage?.call(number, total);
      final page = UyapDocumentPage.fromJson(
        await _post('/list_dosya_evraklar.ajx', {
          'dosyaId': target.id,
          'pageNumber': number,
        }),
      );
      final count = page.pages == 0 ? 1 : page.pages;
      if (number == 1) {
        total = count;
      } else if (count != total) {
        throw StateError('UYAP evrak sayfaları değişti; yeniden deneyin.');
      }
      if (page.grouped.isEmpty && (total > 1 || page.message.isNotEmpty)) {
        if (number == 1 && page.message.isNotEmpty) {
          return UyapCaseDocuments(const [], withheld: page.message);
        }
        throw StateError('UYAP evrak sayfası eksik geldi; yeniden deneyin.');
      }
      final ids = [
        for (final d in page.grouped) '${d.source}|${d.number}|${d.documentId}',
      ]..sort();
      if (!seen.add(ids.join(','))) {
        throw StateError('UYAP evrak sayfası tekrarlandı; yeniden deneyin.');
      }
      pages.add(page);
    }
    return UyapCaseDocuments(keyDocuments(pages));
  });

  /// The file of a document of a case as it was filed — the UDF, not the
  /// PDF the portal shows it as — fetched by this session's ids, as the
  /// portal's own "Evrak İndir" fetches it: by the id of the case opened,
  /// [caseId], and failing that by the case the document came from.
  Future<Uint8List> caseDocumentBytes(
    UyapCaseDocument document, {
    String? caseId,
  }) => _serial(() async {
    if (!connected) throw StateError('UYAP web oturumu açık değil.');
    if (document.documentId.isEmpty) {
      throw UyapStaleDocument(
        'Evrakı indirmek için dosyanın listesini yeniden çekin.',
      );
    }
    final cases = {?caseId, document.caseId}.where((c) => c.isNotEmpty);
    UyapStaleDocument? last;
    for (final id in cases) {
      try {
        return await _viewDocument(
          document.documentId,
          id,
          path: '/download_document_brd.uyap',
        );
      } on UyapStaleDocument catch (e) {
        last = e;
      }
    }
    throw last ??
        UyapStaleDocument(
          'Evrakı indirmek için dosyanın listesini yeniden çekin.',
        );
  });

  Future<Uint8List> _viewDocument(
    String documentId,
    String caseId, {
    String path = '/view_document_brd.uyap',
  }) =>
      // Each try in the one line of documents: three seconds after the
      // download before it, one under another case's id too.
      UyapPace.instance.document(
        () => UyapPace.instance.run(
          () => _viewDocumentNow(documentId, caseId, path: path),
          isUyapFault: _fault,
        ),
      );

  Future<Uint8List> _viewDocumentNow(
    String documentId,
    String caseId, {
    required String path,
  }) async {
    final request = await _http.getUrl(
      _at(path, {'evrakId': documentId, 'dosyaId': caseId}),
    );
    request.followRedirects = false;
    request.headers.set(
      'Accept',
      'application/pdf, application/octet-stream, */*',
    );
    request.headers.set('Referer', '$_origin/giris');
    _putCookies(request);
    final response = await request.close().timeout(const Duration(seconds: 30));
    _takeCookies(response);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 60))) {
      bytes.add(chunk);
      if (bytes.length > 64 * 1024 * 1024) {
        throw StateError('UYAP evrakı 64 MB sınırını aşıyor.');
      }
    }
    final data = bytes.takeBytes();
    final head = utf8
        .decode(
          data.sublist(0, data.length < 512 ? data.length : 512),
          allowMalformed: true,
        )
        .trimLeft();
    if (_down(response.statusCode)) throw _PortalDown(response.statusCode);
    if (response.statusCode == 302 ||
        response.statusCode == 401 ||
        head.startsWith('<')) {
      if (await _sessionEnded(path, response.statusCode)) {
        throw StateError('UYAP oturumu sona erdi. Yeniden bağlanın.');
      }
      throw StateError(odd);
    }
    if (head.startsWith('{') || head.startsWith('[')) {
      Object? parsed;
      try {
        parsed = jsonDecode(utf8.decode(data, allowMalformed: true));
      } catch (_) {}
      final message = parsed is Map
          ? parsed['error'] ?? parsed['message'] ?? parsed['errorCode']
          : null;
      throw UyapStaleDocument(
        'UYAP evrakı vermedi${message == null ? '' : ': $message'}',
      );
    }
    // An empty answer is what a stale id gets.
    if (response.statusCode == 404 || data.isEmpty) {
      throw UyapStaleDocument('UYAP evrakı vermedi; liste yeniden çekilmeli.');
    }
    if (response.statusCode != 200) {
      throw StateError('UYAP evrakı vermedi (HTTP ${response.statusCode}).');
    }
    return data;
  }

  /// No automatic retry: a lost response may follow a successful submission.
  /// [onDispatched] runs just before the request leaves; an error after it
  /// means the outcome is unknown, an error before it means nothing was sent.
  Future<String?> send({
    required UyapCase target,
    required UyapDocumentType type,
    required List<UyapUpload> files,
    void Function()? onDispatched,
  }) => _serial(() async {
    if (!connected) throw StateError('UYAP web oturumu açık değil.');
    if (files.isEmpty) throw StateError('Gönderilecek evrak yok.');
    // A kind UYAP takes a fee for goes through its payment form, which
    // Folio does not fill: sent from here it would arrive unpaid.
    final paid = await _paidCodesNow(target);
    for (final file in files) {
      final kind = file.documentType ?? type;
      if (paid.contains(kind.code)) {
        throw StateError(
          '“${kind.label}” harç ya da ödeme gerektiriyor; Folio ödeme '
          'yapmadığı için gönderilmedi. Bu evrakı UYAP portalından gönderin.',
        );
      }
    }
    if (files.length - 1 > type.attachmentMax) {
      throw StateError('Ek evrak sayısı UYAP sınırını aşıyor.');
    }
    final counts = <String, int>{};
    var totalBytes = 0;
    final items = <Map<String, Object?>>[];
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final itemType = file.documentType ?? type;
      if (p.basename(file.name) != file.name ||
          file.name.contains('"') ||
          file.name.contains('\r') ||
          file.name.contains('\n')) {
        throw StateError('Geçersiz evrak dosya adı.');
      }
      if (file.bytes.isEmpty) throw StateError('${file.name} boş.');
      final extension = p.extension(file.name).toLowerCase();
      if (i == 0 && extension != '.udf') {
        throw StateError('Ana evrak imzalı UDF olmalı.');
      }
      if (extension == '.udf') validateSignedUdf(file.bytes);
      totalBytes += file.bytes.length;
      if (totalBytes > 64 * 1024 * 1024) {
        throw StateError('Gönderim toplamı 64 MB sınırını aşıyor.');
      }
      counts[itemType.code] = (counts[itemType.code] ?? 0) + 1;
      if (itemType.max > 0 && counts[itemType.code]! > itemType.max) {
        throw StateError(
          '${itemType.label} için UYAP evrak adedi sınırı aşıldı.',
        );
      }
      final accepted = itemType.acceptedExtensions;
      if (accepted.isNotEmpty && !accepted.contains(extension)) {
        throw StateError(
          '${file.name} seçilen evrak türü için desteklenmiyor.',
        );
      }
      items.add({
        'id': DateTime.now().millisecondsSinceEpoch + i,
        'tur': itemType.code,
        'turAciklama': itemType.label,
        'mandatory': itemType.mandatory,
        'file': <String, Object?>{},
        'path': 'C:/fakepath/${file.name}',
        'kullaniciEvrakAciklama': file.description,
        'parentId': -1,
        'isVekalet': false,
        'isVekaletBilgiFormu': false,
        'fileId': i + 1,
        'evrakTuruOptionDVO': itemType.toOptionJson(),
      });
    }
    final boundary =
        '----WebKitFormBoundary${DateTime.now().millisecondsSinceEpoch}';
    final bytes = BytesBuilder(copy: false);
    void part(String name, String value) {
      bytes.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="$name"\r\n\r\n$value\r\n',
        ),
      );
    }

    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      bytes.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file_${i + 1}"; '
          'filename="${file.name}"\r\n'
          'Content-Type: application/octet-stream\r\n\r\n',
        ),
      );
      bytes.add(file.bytes);
      bytes.add(utf8.encode('\r\n'));
    }
    part('items', jsonEncode(items));
    part('dosyaId', target.id);
    part('isDusurme', 'false');
    part('evrakTipi', type.operationType);
    part('dosyaNo', target.number);
    part('birimId', target.courtId);
    part('birimAdi', target.courtName);
    bytes.add(utf8.encode('--$boundary--\r\n'));
    final request = await _http.postUrl(_at('/evrakGonder_brd.ajx'));
    request.followRedirects = false;
    request.headers.set(
      'Content-Type',
      'multipart/form-data; boundary=$boundary',
    );
    request.headers.set('Accept', 'application/json, text/plain, */*');
    _putCookies(request);
    final payload = bytes.takeBytes();
    request.contentLength = payload.length;
    request.add(payload);
    late final HttpClientResponse response;
    late final String body;
    onDispatched?.call();
    try {
      response = await request.close().timeout(const Duration(seconds: 60));
      _takeCookies(response);
      body = await _body(response);
    } on TimeoutException {
      try {
        request.abort();
      } catch (_) {}
      _resetTransport();
      rethrow;
    } on SocketException {
      try {
        request.abort();
      } catch (_) {}
      _resetTransport();
      rethrow;
    }
    if (response.statusCode == 302 ||
        response.statusCode == 401 ||
        body.trimLeft().startsWith('<')) {
      if (await _sessionEnded('gönderim', response.statusCode)) {
        throw StateError(
          'UYAP oturumu sona erdi; gönderim sonucunu portalda kontrol edin.',
        );
      }
      throw StateError(
        'UYAP gönderime beklenmeyen bir yanıt verdi; oturum açık. Gönderim '
        'sonucunu portalda kontrol edin.',
      );
    }
    if (response.statusCode != 200) {
      throw StateError(
        'UYAP gönderim yanıtı HTTP ${response.statusCode}. '
        'Tekrar denemeden önce dosyanın evraklarını kontrol edin.',
      );
    }
    final data = jsonDecode(body);
    final result = data is Map
        ? data
        : data is List && data.isNotEmpty && data.first is Map
        ? data.first as Map
        : null;
    if (result == null ||
        !(result['type'] == 'success' ||
            result['success'] == true ||
            result['sonuc'] == true ||
            (result['evrakId']?.toString().isNotEmpty ?? false))) {
      throw StateError(
        'UYAP gönderimi doğrulamadı: '
        '${result?['mesaj'] ?? result?['message'] ?? 'Sonucu portalda kontrol edin.'}',
      );
    }
    return result['evrakId']?.toString();
  });

  static void validateSignedUdf(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final content = archive.findFile('content.xml');
    final signature = archive.findFile('sign.sgn');
    if (content == null ||
        signature == null ||
        UdfSignatureParser.parse(signature.content)
            .where((e) => !e.counterSignature && e.issue == null)
            .isEmpty ||
        !SignedData.covers(
          Uint8List.fromList(signature.content),
          content.content,
        ) ||
        !UdfSignatureParser.verifyDocument(
          signature.content,
          content.content,
        )) {
      throw StateError(
        'UDF imzası eksik, değişmiş veya kriptografik olarak doğrulanamadı.',
      );
    }
  }
}

/// UYAP refused a document handle, typically because it has expired. A fresh
/// "İşlemlerim" query issues new handles.
class UyapStaleDocument extends StateError {
  UyapStaleDocument(super.message);
}

/// A page of a list of cases: [rows] is how many came before they were
/// sifted, [total] what the portal says it has, if it says.
class UyapCasePage {
  const UyapCasePage(this.cases, this.rows, [this.total]);
  final List<UyapCase> cases;
  final int rows;
  final int? total;
}

class UyapOption {
  const UyapOption(this.id, this.label);
  final String id;
  final String label;
}

class UyapCase {
  const UyapCase(
    this.id,
    this.number,
    this.courtId,
    this.courtName, {
    this.listing,
  });
  final String id;
  final String number;
  final String courtId;
  final String courtName;

  /// What the list it was found in says of it besides.
  final UyapCaseListing? listing;

  ({int year, int sequence})? get parsedNumber {
    final match = RegExp(r'(\d{4})\s*/\s*(\d+)').firstMatch(number);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final sequence = int.tryParse(match.group(2)!);
    return year == null || sequence == null
        ? null
        : (year: year, sequence: sequence);
  }

  bool sameCase(UyapCase other) {
    final a = parsedNumber;
    final b = other.parsedNumber;
    return courtId == other.courtId &&
        (a == null || b == null ? number == other.number : a == b);
  }
}

/// A document handed to UYAP. [confirmed] is false when the request left but
/// no success response came back: it may or may not have been registered.
class UyapSendReceipt {
  const UyapSendReceipt({
    required this.target,
    required this.documentName,
    required this.documentType,
    required this.startedAt,
    required this.confirmed,
  });
  final UyapCase target;
  final String documentName;
  final String documentType;
  final DateTime startedAt;
  final bool confirmed;

  /// The same send, read back in another window.
  String get key =>
      '${startedAt.toIso8601String()}|${target.courtId}|${target.number}|'
      '$documentName';

  Map<String, Object?> toJson() => {
    'dosyaId': target.id,
    'dosyaNo': target.number,
    'birimId': target.courtId,
    'birimAdi': target.courtName,
    'evrak': documentName,
    'tur': documentType,
    'baslangic': startedAt.toIso8601String(),
    'onaylandi': confirmed,
  };

  static UyapSendReceipt? fromJson(Object? json) {
    if (json is! Map) return null;
    final at = DateTime.tryParse('${json['baslangic'] ?? ''}');
    if (at == null) return null;
    String s(String k) => '${json[k] ?? ''}';
    return UyapSendReceipt(
      target: UyapCase(s('dosyaId'), s('dosyaNo'), s('birimId'), s('birimAdi')),
      documentName: s('evrak'),
      documentType: s('tur'),
      startedAt: at,
      confirmed: json['onaylandi'] == true,
    );
  }

  /// Pairs each receipt with its "İşlemlerim" record. `evrakId` cannot be used:
  /// UYAP issues it anew in every response. A record belongs to a receipt when
  /// it is for the same case (number + court), was created within minutes of
  /// the send, and preferably names the same document type. Each record is
  /// claimed once, oldest send first, so two sends to one case stay apart.
  static Map<UyapSendReceipt, UyapOperation> match(
    List<UyapSendReceipt> receipts,
    List<UyapOperation> operations,
  ) {
    final result = <UyapSendReceipt, UyapOperation>{};
    final claimed = <UyapOperation>{};
    final ordered = [...receipts]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    for (final receipt in ordered) {
      final type = UyapWebService.fold(receipt.documentType);
      bool typed(UyapOperation op) =>
          type.isNotEmpty && UyapWebService.fold(op.name).contains(type);
      Duration gap(UyapOperation op) =>
          op.time!.difference(receipt.startedAt).abs();
      final candidates =
          operations.where((op) {
            final time = op.time;
            return !claimed.contains(op) &&
                time != null &&
                !time.isBefore(receipt.startedAt.subtract(matchBefore)) &&
                !time.isAfter(receipt.startedAt.add(matchAfter)) &&
                op.isFor(receipt.target);
          }).toList()..sort((a, b) {
            final byType = (typed(a) ? 0 : 1) - (typed(b) ? 0 : 1);
            return byType != 0 ? byType : gap(a).compareTo(gap(b));
          });
      if (candidates.isNotEmpty) {
        result[receipt] = candidates.first;
        claimed.add(candidates.first);
      }
    }
    return result;
  }

  /// Clock skew between this computer and UYAP, and the time a send can take.
  static const matchBefore = Duration(minutes: 5);
  static const matchAfter = Duration(minutes: 10);
}

class UyapParty {
  const UyapParty(this.name, this.role, this.lawyer, this.kind);
  final String name;
  final String role;
  final String lawyer;
  final String kind;

  factory UyapParty.fromMap(Map data) => UyapParty(
    (data['adi'] ?? '').toString().trim(),
    (data['rol'] ?? '').toString().trim(),
    (data['vekil'] ?? '').toString().trim(),
    (data['kisiKurum'] ?? '').toString().trim(),
  );

  String get identity => '$role|$name|$lawyer|$kind';

  static String _who(UyapParty p) => UyapWebService.fold(p.name).trim();

  /// Whether [a] and [b] can be one party by their roles: the same, or one
  /// not told.
  static bool _roles(UyapParty a, UyapParty b) {
    final x = UyapWebService.fold(a.role).trim();
    final y = UyapWebService.fold(b.role).trim();
    return x.isEmpty || y.isEmpty || x == y;
  }

  /// Whether [a] and [b] name one party: the same name, or one the other's
  /// with more after it (UYAP Mobil at times gives a name the web gives
  /// whole), in roles that agree.
  static bool same(UyapParty a, UyapParty b) {
    final x = _who(a), y = _who(b);
    if (x.isEmpty || y.isEmpty || !_roles(a, b)) return false;
    return x == y || x.startsWith('$y ') || y.startsWith('$x ');
  }

  /// The one party of [among] that is [p]: the same name first; else the
  /// one whose name begins as [p]'s does, when only one does. Null when
  /// none is, or when more than one could be: counsel is never carried to
  /// a party guessed.
  static int? matchIn(
    List<UyapParty> among,
    UyapParty p, {
    Set<int> taken = const {},
  }) {
    if (_who(p).isEmpty) return null;
    final exact = [
      for (final (i, k) in among.indexed)
        if (!taken.contains(i) && _who(k) == _who(p) && _roles(k, p)) i,
    ];
    if (exact.length == 1) return exact.single;
    if (exact.length > 1) return null;
    final near = [
      for (final (i, k) in among.indexed)
        if (!taken.contains(i) && same(k, p)) i,
    ];
    return near.length == 1 ? near.single : null;
  }

  /// [kept] with [other]'s added: a party only [other] names comes in, one
  /// both name keeps what [kept] had and takes only what it lacked (role,
  /// counsel, kind). None is taken away, none named twice; one [other]
  /// names that could be more than one kept is left out. One to one: a
  /// kept party takes from one of [other]'s at most.
  static List<UyapParty> merge(List<UyapParty> kept, List<UyapParty> other) {
    if (kept.isEmpty) return other;
    if (other.isEmpty) return kept;
    final out = [...kept];
    final taken = <int>{};
    for (final p in other) {
      final at = matchIn(out, p, taken: taken);
      if (at != null) {
        taken.add(at);
        out[at] = out[at].filledFrom(p);
        continue;
      }
      // Ambiguous ("ALİ" beside two ALİs), or one already matched: not
      // added again.
      if (out.any((k) => same(k, p))) continue;
      if (_who(p).isEmpty) continue;
      out.add(p);
    }
    return out;
  }

  /// [winner] as it is, each party taking from [kept]'s same party only what
  /// it lacks: a newer list from the source that owns the parties, which
  /// still keeps counsel an older reading knew. One to one: a kept party
  /// gives to one of [winner]'s at most.
  static List<UyapParty> fill(List<UyapParty> winner, List<UyapParty> kept) {
    final taken = <int>{};
    return [
      for (final p in winner)
        switch (matchIn(kept, p, taken: taken)) {
          // Both ways one: a kept "ALİ" that two of the new list could be
          // gives to neither.
          final i?
              when (_who(kept[i]) == _who(p) ||
                      winner.where((w) => same(w, kept[i])).length == 1) &&
                  taken.add(i) =>
            p.filledFrom(kept[i]),
          _ => p,
        },
    ];
  }

  UyapParty filledFrom(UyapParty o) => UyapParty(
    name.length >= o.name.length || !same(this, o) ? name : o.name,
    role.isNotEmpty ? role : o.role,
    lawyer.isNotEmpty ? lawyer : o.lawyer,
    kind.isNotEmpty ? kind : o.kind,
  );
}

class UyapOperation {
  const UyapOperation({
    required this.orderNumber,
    required this.date,
    required this.court,
    required this.caseNumber,
    required this.caseId,
    required this.name,
    required this.status,
    required this.owner,
    required this.documentId,
    required this.globalDocumentId,
    required this.documentNumber,
    required this.documentDate,
    required this.documentType,
  });
  final String orderNumber;
  final String date;
  final String court;
  final String caseNumber;
  final String caseId;
  final String name;
  final String status;
  final String owner;
  final String documentId;
  final String globalDocumentId;
  final String documentNumber;
  final String documentDate;
  final String documentType;

  factory UyapOperation.fromMap(Map data) => UyapOperation(
    orderNumber: (data['isEmirNo'] ?? '').toString(),
    date: (data['isEmirTarihi'] ?? '').toString(),
    court: (data['birimAdi'] ?? '').toString(),
    caseNumber: (data['dosyaNo'] ?? '').toString(),
    caseId: UyapWebService._id(data['dosyaId']),
    name: (data['name'] ?? '').toString(),
    status: (data['isinDurumu'] ?? '').toString(),
    owner: (data['isinSahibi'] ?? '').toString(),
    documentId: UyapWebService._id(data['evrakId']),
    globalDocumentId: UyapWebService._id(data['ggEvrakId']),
    documentNumber: (data['birimEvrakNo'] ?? data['evrakNo'] ?? '').toString(),
    documentDate: (data['birimEvrakTarihi'] ?? '').toString(),
    documentType: (data['evrakTuru'] ?? '').toString(),
  );

  bool get pending {
    final value = UyapWebService.fold(status);
    return value.contains('devam') ||
        value.contains('bekle') ||
        value.contains('islemde');
  }

  bool get completed => UyapWebService.fold(status).contains('tamamlan');

  /// `isEmirTarihi`, measured as "2026-06-15 14:44:55.0"; "15.6.2026 14:44"
  /// is accepted as well. Null when UYAP sends neither.
  DateTime? get time {
    final iso = DateTime.tryParse(date.trim());
    if (iso != null) return iso;
    final m = RegExp(
      r'^(\d{1,2})\.(\d{1,2})\.(\d{4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?',
    ).firstMatch(date.trim());
    if (m == null) return null;
    int at(int i) => int.parse(m.group(i) ?? '0');
    return DateTime(at(3), at(2), at(1), at(4), at(5), at(6));
  }

  /// Same case by number and court name; `dosyaId` differs in every response.
  bool isFor(UyapCase target) {
    final parts = target.parsedNumber;
    return parts != null &&
        UyapWebService._sameCaseNumber(
          caseNumber,
          parts.year,
          parts.sequence,
        ) &&
        UyapWebService.fold(court) == UyapWebService.fold(target.courtName);
  }
}

class UyapDocumentType {
  const UyapDocumentType(
    this.code,
    this.label,
    this.operationType,
    this.mandatory,
    this.max,
    this.attachmentMax,
    this.acceptedExtensions,
  );
  final String code;
  final String label;
  final String operationType;
  final bool mandatory;
  final int max;
  final int attachmentMax;
  final Set<String> acceptedExtensions;

  factory UyapDocumentType.fromMap(Map data) => UyapDocumentType(
    (data['turKodu'] ?? data['tur']).toString(),
    (data['aciklama'] ?? data['label'] ?? '').toString(),
    (data['islemTipi'] ?? '1').toString(),
    data['mandatory'] == true,
    data['max'] is int ? data['max'] as int : 1,
    data['ekEvrakMax'] is int ? data['ekEvrakMax'] as int : 0,
    {
      for (final value
          in data['acceptTypeList'] is List
              ? data['acceptTypeList'] as List
              : const ['.udf'])
        value.toString().toLowerCase(),
    },
  );

  Map<String, Object?> toOptionJson() => {
    'tur': code,
    'label': label,
    'mandatory': mandatory,
    'max': max,
    'ekEvrakMax': attachmentMax,
    'sablonTurKodu': '',
    'acceptTypeList': acceptedExtensions.toList(),
  };
}

class UyapUpload {
  const UyapUpload(
    this.name,
    this.bytes, {
    this.description = '',
    this.documentType,
  });
  final String name;
  final Uint8List bytes;
  final String description;
  final UyapDocumentType? documentType;
}

/// How a UYAP session was opened.
enum UyapLoginRoute {
  /// With the card, through the Adalet E-İmza application on this computer.
  tray,

  /// Through e-Devlet, by mobile signature.
  mobile,

  /// Through e-Devlet, by e-signature.
  eSignature,
}

/// Who is logged into UYAP, how, and since when.
class UyapSession {
  const UyapSession({
    required this.user,
    required this.since,
    required this.route,
  });

  /// Measured: a portal session answered at 164 and 174 minutes and was
  /// gone at 175. Asking does not lengthen it, and only a new signature
  /// renews it, so this is the time it is shown to have, no more.
  static const lifetime = Duration(hours: 2, minutes: 55);

  final String user;
  final DateTime since;
  final UyapLoginRoute route;

  DateTime get expires => since.add(lifetime);

  Duration remaining([DateTime? now]) {
    final left = expires.difference(now ?? DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }
}

/// How to log in through e-Devlet: what the portal and e-Devlet call it.
enum EdevletMethod {
  mobile('m', '2'),
  eSignature('t', '3');

  const EdevletMethod(this.portal, this.edevlet);

  /// `login_type` for the portal.
  final String portal;

  /// `loginTypeIndex` for e-Devlet: which of its methods opens first.
  final String edevlet;
}

/// A login through e-Devlet half way: the page to show, and the state the
/// portal bound to its session.
class EdevletLogin {
  const EdevletLogin({
    required this.method,
    required this.state,
    required this.page,
  });
  final EdevletMethod method;
  final String state;
  final Uri page;
}

/// The documents of a case: all of them, or none and why, when UYAP
/// withholds them ("Cumhuriyet savcısının onayı sonrası…").
class UyapCaseDocuments {
  const UyapCaseDocuments(this.documents, {this.withheld});
  final List<UyapCaseDocument> documents;
  final String? withheld;
}

/// UYAP Web not answering for now (HTTP 429 or 5xx): its page is often
/// HTML, yet the session holds.
bool _down(int status) => status == 429 || status >= 500;

class _PortalDown implements Exception {
  const _PortalDown(this.status);
  final int status;

  @override
  String toString() => uyapStatus('UYAP Web', status);
}
