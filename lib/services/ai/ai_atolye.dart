import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel;

import '../security/secret_store.dart';
import 'ai_events.dart';

/// Where Atölye's bridge listens on this phone, and Folio's own key to it.
class AtolyeLink {
  const AtolyeLink(this.port, this.token);
  final int port;
  final String token;
}

/// One of the programs Atölye runs in the phone's Termux, as it says.
class AtolyeAgent {
  const AtolyeAgent(this.name, {this.installed = false, this.signedIn = false});
  final String name;
  final bool installed, signedIn;
}

/// Atölye could not answer, said in Turkish. [unlinked] when its key to
/// Folio was taken back (the lawyer removed Folio in Atölye); [lost] when
/// the conversation asked of is gone, to be asked again from the start.
class AtolyeFailure implements Exception {
  const AtolyeFailure(
    this.message, {
    this.unlinked = false,
    this.lost = false,
    this.timedOut = false,
  });
  final String message;
  final bool unlinked, lost, timedOut;
  @override
  String toString() => message;
}

/// Atölye (tr.com.lifeos.atolye): Claude Code and Codex in the phone's
/// Termux, behind a bridge on 127.0.0.1 that Folio speaks to over a
/// WebSocket. Folio gets a key of its own once, from Atölye's own screen;
/// the key and the port stay on this phone (never synced). The bridge runs
/// the programs in a folder of its own and takes the document's text in the
/// message; one that can ([toolsIn]) gives them Folio's tools as an MCP
/// server whose messages it brings here ("mcp") and Folio answers
/// ("mcp_yanit").
abstract final class AiAtolye {
  static const _channel = MethodChannel('lifeos_evrak/documents');

  /// Where the key is kept (SecretStore): on this phone alone, not among
  /// the keys synced to the lawyer's other devices.
  static const secret = 'atolye';

  /// Whether Atölye is on this phone: only then is it offered at all.
  static final installed = ValueNotifier<bool>(false);

  /// Whether Folio has its key.
  static final linked = ValueNotifier<bool>(false);

  /// What Atölye last said of its programs' allowance, by program
  /// ("claude", "codex"): as it greets Folio, and after each turn.
  static final quotas = ValueNotifier<Map<String, Object?>>(const {});

  static void _quotas(Object? said) {
    if (said is! Map || said.isEmpty) return;
    quotas.value = {...quotas.value, ...said.cast<String, Object?>()};
  }

  @visibleForTesting
  static bool? installedForTest;

  /// A test's own store for the key.
  @visibleForTesting
  static SecretStore? storeForTest;

  static SecretStore get _store => storeForTest ?? SecretStore();

  /// [installed] and [linked] looked at again: at the start, and when the
  /// settings are opened.
  static Future<void> look() async {
    var here = installedForTest ?? false;
    if (installedForTest == null && Platform.isAndroid) {
      try {
        here = await _channel.invokeMethod<bool>('atolyeKurulu') ?? false;
      } catch (_) {}
    }
    installed.value = here;
    linked.value = here && await link() != null;
  }

  static Future<AtolyeLink?> link() async {
    try {
      final kept = await _store.read(secret);
      final port = kept?['port'];
      final token = kept?['token'];
      if (port is int && port > 0 && token is String && token.isNotEmpty) {
        return AtolyeLink(port, token);
      }
    } catch (_) {}
    return null;
  }

  /// Folio's key kept: [link] from now on.
  static Future<void> keep(AtolyeLink link) async {
    await _store.write(secret, {'port': link.port, 'token': link.token});
    linked.value = true;
  }

  /// Atölye's screen asked for Folio's key; null when it was given, else
  /// what Atölye said (refused, bridge not running, bridge too old).
  static Future<String?> connect() async {
    try {
      final got = await _channel.invokeMapMethod<String, Object?>(
        'atolyeBaglan',
      );
      if (got == null) return 'Atölye yanıt vermedi.';
      final port = got['port'];
      final token = got['token'];
      if (port is int && token is String && token.isNotEmpty) {
        await keep(AtolyeLink(port, token));
        return null;
      }
      return '${got['hata'] ?? 'Bağlantı kurulamadı.'}';
    } catch (e) {
      return 'Atölye açılamadı: $e';
    }
  }

  /// The key forgotten: asked for again with "Bağla".
  static Future<void> forget() async {
    try {
      await _store.remove(secret);
    } catch (_) {}
    linked.value = false;
  }

  /// How a WebSocket to the bridge is opened; a test's own.
  @visibleForTesting
  static Future<WebSocket> Function(Uri uri) open = _open;

  static Future<WebSocket> _open(Uri uri) => WebSocket.connect('$uri');

  static Future<AtolyeSocket> _connect() async {
    final l = await link();
    if (l == null) {
      throw const AtolyeFailure(
        'Folio Atölye’ye bağlı değil. Ayarlar › Yapay zekâ’dan “Bağla”ya '
        'basın.',
        unlinked: true,
      );
    }
    final WebSocket ws;
    try {
      ws = await open(Uri.parse('ws://127.0.0.1:${l.port}'))
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      throw const AtolyeFailure(
        'Atölye’nin köprüsüne ulaşılamadı. Atölye’yi açıp Termux’ta köprünün '
        'çalıştığına bakın.',
      );
    }
    final socket = AtolyeSocket(ws);
    try {
      socket.hello = await socket.request('hello', {'token': l.token});
      _quotas(socket.hello['kotalar']);
    } on AtolyeFailure catch (e) {
      await socket.close();
      if (e.unlinked || e.message == 'yetkisiz') {
        await forget();
        throw const AtolyeFailure(
          'Atölye Folio’nun bağlantısını kaldırmış. Ayarlar › Yapay zekâ’dan '
          'yeniden “Bağla”ya basın.',
          unlinked: true,
        );
      }
      rethrow;
    }
    return socket;
  }

  /// The programs in Termux and whether each is signed in.
  static Future<List<AtolyeAgent>> agents() async {
    final socket = await _connect();
    try {
      return agentsIn(socket.hello['ajanlar']);
    } finally {
      await socket.close();
    }
  }

  @visibleForTesting
  static List<AtolyeAgent> agentsIn(Object? list) => [
    for (final a in list is List ? list : const [])
      if (a is Map)
        AtolyeAgent(
          '${a['ad']}',
          installed: a['kurulu'] == true,
          signedIn: a['giris'] == true,
        ),
  ];

  /// Whether the bridge that said [hello] brings a program's calls of
  /// Folio's tools here.
  static bool toolsIn(Map<String, Object?> hello) {
    final can = hello['yetenekler'];
    return can is List && can.contains('dis_mcp');
  }

  /// Whether this phone's bridge gives Folio's tools; null when it cannot
  /// be reached.
  static Future<bool?> givesTools() async {
    try {
      final socket = await _connect();
      try {
        return toolsIn(socket.hello);
      } finally {
        await socket.close();
      }
    } catch (_) {
      return null;
    }
  }

  /// How long it may go quiet, and the longest an answer may take.
  static const quiet = Duration(minutes: 6);
  static const longest = Duration(minutes: 30);

  /// [prompt] answered by [agent] ("claude", "codex") in Atölye: in the
  /// conversation [session] when given, else a new one, whose id is told to
  /// [onSession]. What it does on the way goes to [onEvent]; its tools are
  /// asked of the lawyer there ([AiApproval]). With [tools], a new
  /// conversation is given Folio's tools when the bridge can ([toolsIn]):
  /// each MCP message the program sends is answered by [tools], and
  /// [onTools] told whether they were given.
  static Future<String> ask(
    String agent,
    String prompt, {
    String? session,
    String? model,
    String? effort,
    Future<Map<String, Object?>?> Function(Map<String, Object?> message)? tools,
    void Function(bool given)? onTools,
    void Function(String id)? onSession,
    void Function(AiEvent event)? onEvent,
    Future<void>? cancel,
  }) async {
    final socket = await _connect();
    try {
      var id = session;
      if (id == null) {
        final give = tools != null && toolsIn(socket.hello);
        final opened = await socket.request('oturum_ac', {
          'ajan': agent,
          'mod': 'sor',
          'model': ?model,
          'effort': ?effort,
          'baslik': 'Folio',
          if (give) 'mcp': mcpName,
        });
        onTools?.call(give);
        final o = opened['oturum'];
        id = o is Map ? '${o['id'] ?? ''}' : '';
        if (id.isEmpty) throw const AtolyeFailure('Atölye oturum açamadı.');
      }
      onSession?.call(id);
      final reader = AtolyeTurn(
        onEvent: onEvent,
        answer: (rid, decision) => socket.request('onay', {
          'oturum': id,
          'rid': rid,
          'karar': decision,
        }),
      );
      final sid = id;
      final listening = socket.events.listen((e) {
        if (e['oturum'] != sid) return;
        if (e['ev'] == 'mcp') {
          reader.heard = DateTime.now();
          unawaited(_answerTool(socket, sid, e, tools, reader));
          return;
        }
        reader.read(e);
      });
      unawaited(
        cancel?.then((_) async {
          reader.stop();
          try {
            await socket.request('durdur', {'oturum': sid});
          } catch (_) {}
        }),
      );
      unawaited(
        socket.closed.then((_) {
          reader.fail(const AtolyeFailure('Atölye ile bağlantı kesildi.'));
        }),
      );
      try {
        await socket.request('gonder', {'oturum': id, 'metin': prompt});
      } on AtolyeFailure catch (e) {
        if (e.message.contains('oturum bulunamadı')) {
          throw AtolyeFailure(e.message, lost: true);
        }
        rethrow;
      }
      final began = DateTime.now();
      final watch = Timer.periodic(const Duration(seconds: 5), (_) {
        final now = DateTime.now();
        if (now.difference(reader.heard) > quiet) {
          reader.fail(
            AtolyeFailure(
              'Atölye ${quiet.inMinutes} dakikadır hiçbir şey yapmadı; '
              'durduruldu.',
              timedOut: true,
            ),
          );
        } else if (now.difference(began) > longest) {
          reader.fail(
            AtolyeFailure(
              'Atölye ${longest.inMinutes} dakikada bitiremedi; durduruldu.',
              timedOut: true,
            ),
          );
        }
      });
      try {
        return await reader.done;
      } on AtolyeFailure catch (e) {
        if (e.timedOut) {
          try {
            await socket.request('durdur', {'oturum': sid});
          } catch (_) {}
        }
        rethrow;
      } finally {
        watch.cancel();
        await listening.cancel();
      }
    } finally {
      await socket.close();
    }
  }

  /// The name Folio's tools go by in the program: `mcp__folio__…`.
  static const mcpName = 'folio';

  /// A program's MCP message answered by [tools] and given back to the
  /// bridge; a notification is not answered.
  static Future<void> _answerTool(
    AtolyeSocket socket,
    String session,
    Map<String, Object?> e,
    Future<Map<String, Object?>?> Function(Map<String, Object?> message)? tools,
    AtolyeTurn reader,
  ) async {
    final message = e['mesaj'];
    if (message is! Map) return;
    final m = message.cast<String, Object?>();
    final id = m['id'];
    Map<String, Object?>? answer;
    try {
      answer = tools == null
          ? {
              'jsonrpc': '2.0',
              'id': id,
              'error': {
                'code': -32601,
                'message': 'Folio bu konuşmaya araç vermiyor.',
              },
            }
          : await tools(m);
    } catch (err) {
      answer = {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': -32603, 'message': 'Folio: $err'},
      };
    }
    if (id == null || answer == null) return;
    reader.heard = DateTime.now();
    try {
      await socket.request('mcp_yanit', {
        'oturum': session,
        'no': e['no'],
        'mesaj': answer,
      });
    } catch (_) {
      // The program hears nothing: the bridge answers it as timed out.
    }
  }
}

/// One WebSocket to the bridge: requests answered by their number, the
/// rest events.
class AtolyeSocket {
  AtolyeSocket(this._ws) {
    _ws.listen(
      (raw) {
        Object? m;
        try {
          m = jsonDecode('$raw');
        } catch (_) {
          return;
        }
        if (m is! Map) return;
        final message = m.cast<String, Object?>();
        // An event has a number of the bridge's own ("mcp"): only what
        // is not an event answers a request.
        final no = message['no'];
        if (!message.containsKey('ev') &&
            no is int &&
            _waiting.containsKey(no)) {
          final c = _waiting.remove(no)!;
          if (message.containsKey('hata')) {
            final said = '${message['hata']}';
            c.completeError(AtolyeFailure(said, unlinked: said == 'yetkisiz'));
          } else {
            final r = message['sonuc'];
            c.complete(r is Map ? r.cast<String, Object?>() : const {});
          }
          return;
        }
        if (message['ev'] == 'kota' && message['ajan'] is String) {
          AiAtolye._quotas({message['ajan']: message['pencereler']});
        }
        if (message.containsKey('ev')) _events.add(message);
      },
      onDone: _end,
      onError: (Object _) => _end(),
      cancelOnError: true,
    );
  }

  final WebSocket _ws;
  final _waiting = <int, Completer<Map<String, Object?>>>{};
  final _events = StreamController<Map<String, Object?>>.broadcast();
  final _closed = Completer<void>();
  var _no = 0;

  /// What the bridge said to "hello".
  Map<String, Object?> hello = const {};

  Stream<Map<String, Object?>> get events => _events.stream;

  /// Completed when the bridge closes the connection.
  Future<void> get closed => _closed.future;

  void _end() {
    final unlinked = _ws.closeCode == 4401;
    for (final c in _waiting.values) {
      c.completeError(
        unlinked
            ? const AtolyeFailure('yetkisiz', unlinked: true)
            : const AtolyeFailure('Atölye ile bağlantı kesildi.'),
      );
    }
    _waiting.clear();
    if (!_closed.isCompleted) _closed.complete();
  }

  Future<Map<String, Object?>> request(String op, Map<String, Object?> args) {
    final no = ++_no;
    final c = _waiting[no] = Completer<Map<String, Object?>>();
    try {
      _ws.add(jsonEncode({'no': no, 'op': op, ...args}));
    } catch (_) {
      _waiting.remove(no);
      return Future.error(const AtolyeFailure('Atölye ile bağlantı kesildi.'));
    }
    return c.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () {
        _waiting.remove(no);
        throw const AtolyeFailure('Atölye yanıt vermedi.');
      },
    );
  }

  Future<void> close() async {
    if (!_closed.isCompleted) _closed.complete();
    try {
      await _ws.close();
    } catch (_) {}
    await _events.close();
  }
}

/// One answer read from the bridge's events: Folio's own [AiEvent]s on the
/// way, and the answer itself, the text written after its last tool.
class AtolyeTurn {
  AtolyeTurn({this.onEvent, required this.answer}) {
    // A turn that never got under way (its message refused) is not
    // waited on: its failure is not an unhandled one.
    _done.future.ignore();
  }

  final void Function(AiEvent event)? onEvent;
  final Future<void> Function(String rid, String decision) answer;

  final _done = Completer<String>();
  Future<String> get done => _done.future;

  DateTime heard = DateTime.now();

  /// The text blocks of the answer, by the bridge's key, as written.
  final _blocks = <String, String>{};

  /// The blocks since its last tool: the answer.
  final _last = <String>[];
  final _thoughts = <String>{};
  var _wrote = false;
  var _stopped = false;

  void stop() {
    _stopped = true;
    fail(const AtolyeFailure('Durduruldu.'));
  }

  void fail(AtolyeFailure e) {
    if (!_done.isCompleted) _done.completeError(e);
  }

  void _say(AiEvent e) => onEvent?.call(e);

  void _text(String key, String text, {required bool whole}) {
    final known = _blocks[key];
    if (known == null) {
      // A new block: what it wrote before a tool was a remark on the way.
      _say(AiWriting(text, restart: _wrote && _last.isEmpty));
      _blocks[key] = text;
      _last.add(key);
      _wrote = true;
      return;
    }
    if (!whole) {
      _blocks[key] = known + text;
      _say(AiWriting(text));
    } else {
      // The block whole: what its parts left out is added.
      _blocks[key] = text;
      if (text.startsWith(known) && text.length > known.length) {
        _say(AiWriting(text.substring(known.length)));
      }
    }
  }

  String get text => [
    for (final k in _last)
      if (_blocks[k]?.trim() case final t? when t.isNotEmpty) t,
  ].join('\n\n');

  void read(Map<String, Object?> e) {
    heard = DateTime.now();
    if (_stopped) return;
    final key = '${e['anahtar'] ?? ''}';
    final said = '${e['metin'] ?? ''}';
    switch (e['ev']) {
      case 'parca':
        _text(key, said, whole: false);
      case 'metin':
        _text(key, said, whole: true);
      case 'dusunce_parca':
        _thoughts.add(key);
        _say(AiThought(said));
      case 'dusunce':
        if (_thoughts.add(key) && said.trim().isNotEmpty) {
          _say(AiThought('$said\n'));
        }
      case 'arac':
        _last.clear();
        final input = e['girdi'];
        _say(
          AiStep(
            '${e['aid'] ?? ''}',
            '${e['ad'] ?? ''}',
            args: input is Map ? input.cast<String, Object?>() : const {},
          ),
        );
      case 'arac_sonuc':
        _say(AiStep('${e['aid'] ?? ''}', '', done: true));
      case 'onay':
        final rid = '${e['rid'] ?? ''}';
        _say(
          AiApproval(
            rid,
            '${e['arac'] ?? ''}',
            '${e['ozet'] ?? ''}',
            reason: '${e['neden'] ?? ''}',
            answer: (decision) => answer(rid, decision),
          ),
        );
      case 'onay_kapandi':
        _say(AiApprovalClosed('${e['rid'] ?? ''}'));
      case 'uyari':
        if (said.trim().isNotEmpty) _say(AiThought('Atölye: $said\n'));
      case 'bitti':
        final error = e['hata'];
        if (error != null && '$error'.trim().isNotEmpty) {
          fail(AtolyeFailure('Atölye: $error'));
        } else if (text.trim().isEmpty) {
          fail(const AtolyeFailure('Atölye’deki program yanıt vermedi.'));
        } else if (!_done.isCompleted) {
          _done.complete(text);
        }
    }
  }
}
