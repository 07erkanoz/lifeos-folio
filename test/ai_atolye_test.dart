import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:evrak_convert/ui/ai/ai_settings_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evrak_convert/services/ai/ai_assistant.dart';
import 'package:evrak_convert/services/ai/ai_atolye.dart';
import 'package:evrak_convert/services/ai/ai_draft.dart';
import 'package:evrak_convert/services/ai/ai_groq.dart';
import 'package:evrak_convert/services/platform/app_directories.dart';
import 'package:evrak_convert/services/security/secret_store.dart';

/// The key kept in memory, as a phone's keystore would.
class _Store extends SecretStore {
  final kept = <String, Map<String, Object?>>{};
  @override
  Future<bool> write(String name, Map<String, Object?> value) async {
    kept[name] = value;
    return true;
  }

  @override
  Future<Map<String, Object?>?> read(String name) async => kept[name];

  @override
  Future<void> remove(String name) async => kept.remove(name);
}

/// Atölye's bridge as Folio meets it: hello with the key, a session
/// opened, a message answered with events.
class _Bridge {
  _Bridge._(this.server);
  final HttpServer server;
  final requests = <Map<String, Object?>>[];
  String token = 'folio-anahtar';

  /// What it says it can ("dis_mcp": Folio's tools for its programs).
  List<String> can = const [];

  /// What Folio answered a program's MCP messages with.
  final toolAnswers = <Map<String, Object?>>[];

  /// What a "gonder" is answered with, as events after its result.
  List<Map<String, Object?>> Function(String session) reply = (s) => [
    {'ev': 'durum', 'oturum': s, 'durum': 'calisiyor'},
    {'ev': 'parca', 'oturum': s, 'anahtar': 'm1#0', 'metin': 'Ön'},
    {'ev': 'metin', 'oturum': s, 'anahtar': 'm1#0', 'metin': 'Önce bakayım.'},
    {'ev': 'arac', 'oturum': s, 'aid': 't1', 'ad': 'Read', 'girdi': {}},
    {
      'ev': 'onay',
      'oturum': s,
      'rid': 'r1',
      'arac': 'Bash',
      'ozet': 'ls',
      'neden': '',
    },
  ];

  static Future<_Bridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final b = _Bridge._(server);
    server.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      ws.listen((raw) {
        final m = (jsonDecode('$raw') as Map).cast<String, Object?>();
        b.requests.add(m);
        void answer(Object? result) =>
            ws.add(jsonEncode({'no': m['no'], 'sonuc': result}));
        switch (m['op']) {
          case 'hello':
            if (m['token'] != b.token) {
              ws.add(jsonEncode({'no': m['no'], 'hata': 'yetkisiz'}));
              unawaited(ws.close(4401, 'yetkisiz'));
              return;
            }
            answer({
              'surum': '0.18.0',
              'yetenekler': b.can,
              'istemci': 'com.erkanoz.evrak_convert',
              'ajanlar': [
                {'ad': 'claude', 'kurulu': true, 'giris': true},
                {'ad': 'codex', 'kurulu': true, 'giris': false},
              ],
              'onaylar': [],
              'kotalar': {
                'claude': [
                  {'ad': '5 saat', 'kullanim': 42},
                  {'ad': 'hafta', 'kullanim': 7},
                ],
              },
            });
          case 'oturum_ac':
            answer({
              'oturum': {'id': 'o1'},
            });
          case 'gonder':
            if (m['oturum'] != 'o1') {
              ws.add(jsonEncode({'no': m['no'], 'hata': 'oturum bulunamadı'}));
              return;
            }
            answer({});
            for (final e in b.reply('o1')) {
              ws.add(jsonEncode(e));
            }
          case 'onay':
            answer({});
            ws.add(
              jsonEncode({'ev': 'onay_kapandi', 'oturum': 'o1', 'rid': 'r1'}),
            );
            ws.add(
              jsonEncode({
                'ev': 'arac_sonuc',
                'oturum': 'o1',
                'aid': 't1',
                'hata': false,
              }),
            );
            // Another conversation's event is not this one's.
            ws.add(
              jsonEncode({
                'ev': 'metin',
                'oturum': 'baska',
                'anahtar': 'x',
                'metin': 'Başkası',
              }),
            );
            ws.add(
              jsonEncode({
                'ev': 'metin',
                'oturum': 'o1',
                'anahtar': 'm2#0',
                'metin': 'Kira ihtarı gerekir.',
              }),
            );
            ws.add(jsonEncode({'ev': 'bitti', 'oturum': 'o1'}));
          case 'mcp_yanit':
            answer({});
            b.toolAnswers.add((m['mesaj'] as Map).cast<String, Object?>());
            ws.add(
              jsonEncode({
                'ev': 'metin',
                'oturum': 'o1',
                'anahtar': 'm3#0',
                'metin': 'Perşembe 10:00 duruşma var.',
              }),
            );
            ws.add(jsonEncode({'ev': 'bitti', 'oturum': 'o1'}));
          case 'durdur':
            answer({});
        }
      });
    });
    return b;
  }
}

/// Folio's tools as a test has them: the agenda has a hearing, the
/// notices cannot be read.
class _Tools implements FolioToolHost {
  _Tools({this.empty = false});
  final bool empty;
  @override
  Future<List<Map<String, Object?>>> tools() async => const [];
  @override
  Future<String> call(String name, Map<String, Object?> args) async => empty
      ? ''
      : name == 'ajanda'
      ? 'Perşembe 10:00 Asliye Hukuk'
      : '{"hata":"yok"}';
  @override
  Future<void> close() async {}
}

void main() {
  late _Bridge bridge;
  late _Store store;

  setUp(() async {
    bridge = await _Bridge.start();
    store = _Store();
    AiAtolye.storeForTest = store;
    await AiAtolye.keep(AtolyeLink(bridge.server.port, 'folio-anahtar'));
  });

  tearDown(() async {
    AiAtolye.storeForTest = null;
    AiAtolye.installedForTest = null;
    await bridge.server.close(force: true);
  });

  test('the programs in Termux and their use, as hello says', () async {
    final agents = await AiAtolye.agents();
    expect(agents.map((a) => a.name), ['claude', 'codex']);
    expect(agents.first.signedIn, isTrue);
    expect(agents.last.signedIn, isFalse);
    expect(bridge.requests.first, {
      'no': 1,
      'op': 'hello',
      'token': 'folio-anahtar',
    });
  });

  test('an answer: a session opened, a tool asked of the lawyer, the text '
      'after its last tool', () async {
    final events = <AiEvent>[];
    String? session;
    final answer = await AiAtolye.ask(
      'claude',
      'Kiracı ödemiyor.',
      model: 'opus',
      effort: 'high',
      onSession: (id) => session = id,
      onEvent: (e) {
        events.add(e);
        if (e is AiApproval) unawaited(e.answer('izin'));
      },
    );
    expect(answer, 'Kira ihtarı gerekir.');
    expect(session, 'o1');
    final opened = bridge.requests.firstWhere((r) => r['op'] == 'oturum_ac');
    expect(opened['ajan'], 'claude');
    expect(opened['mod'], 'sor');
    expect(opened['model'], 'opus');
    expect(opened['effort'], 'high');
    final sent = bridge.requests.firstWhere((r) => r['op'] == 'gonder');
    expect(sent['metin'], 'Kiracı ödemiyor.');
    expect(sent.containsKey('ekler'), isFalse);
    expect(
      bridge.requests.firstWhere((r) => r['op'] == 'onay'),
      containsPair('karar', 'izin'),
    );
    // What it said before its tool was a remark on the way.
    final writing = events.whereType<AiWriting>().toList();
    expect(writing.first.text, 'Ön');
    expect(writing[1].text, 'ce bakayım.');
    expect(writing.last.restart, isTrue);
    expect(events.whereType<AiStep>().last.done, isTrue);
    expect(events.whereType<AiApprovalClosed>().single.id, 'r1');
  });

  test(
    'the conversation goes on in its session; one gone is said so',
    () async {
      final answer = await AiAtolye.ask(
        'claude',
        'Devam',
        session: 'o1',
        onEvent: (e) {
          if (e is AiApproval) unawaited(e.answer('red'));
        },
      );
      expect(answer, 'Kira ihtarı gerekir.');
      expect(bridge.requests.where((r) => r['op'] == 'oturum_ac'), isEmpty);
      await expectLater(
        AiAtolye.ask('claude', 'Devam', session: 'yok'),
        throwsA(isA<AtolyeFailure>().having((e) => e.lost, 'lost', isTrue)),
      );
    },
  );

  test('a bridge that can is given Folio\'s tools; their calls are answered '
      'here', () async {
    bridge.can = const ['dis_mcp'];
    bridge.reply = (s) => [
      // A notification is not answered; its number is the bridge's own.
      {
        'ev': 'mcp',
        'oturum': s,
        'no': 1,
        'mesaj': {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
      },
      {
        'ev': 'mcp',
        'oturum': s,
        'no': 2,
        'mesaj': {
          'jsonrpc': '2.0',
          'id': 7,
          'method': 'tools/call',
          'params': {'name': 'ajanda', 'arguments': {}},
        },
      },
    ];
    final asked = <Map<String, Object?>>[];
    bool? given;
    final answer = await AiAtolye.ask(
      'claude',
      'Bu hafta duruşmalarım neler?',
      tools: (m) async {
        asked.add(m);
        return m['id'] == null
            ? null
            : {
                'jsonrpc': '2.0',
                'id': m['id'],
                'result': {
                  'content': [
                    {'type': 'text', 'text': 'Perşembe 10:00'},
                  ],
                },
              };
      },
      onTools: (g) => given = g,
    );
    expect(answer, 'Perşembe 10:00 duruşma var.');
    expect(given, isTrue);
    expect(
      bridge.requests.firstWhere((r) => r['op'] == 'oturum_ac')['mcp'],
      'folio',
    );
    expect(asked, hasLength(2));
    final sent = bridge.requests.singleWhere((r) => r['op'] == 'mcp_yanit');
    expect(sent['oturum'], 'o1');
    expect(sent['no'], 2);
    expect(bridge.toolAnswers.single['id'], 7);
  });

  test('a bridge that cannot is not asked for them', () async {
    bool? given;
    await AiAtolye.ask(
      'claude',
      'Soru',
      tools: (m) async => null,
      onTools: (g) => given = g,
      onEvent: (e) {
        if (e is AiApproval) unawaited(e.answer('izin'));
      },
    );
    expect(given, isFalse);
    expect(
      bridge.requests
          .firstWhere((r) => r['op'] == 'oturum_ac')
          .containsKey('mcp'),
      isFalse,
    );
    expect(await AiAtolye.givesTools(), isFalse);
    bridge.can = const ['dis_mcp'];
    expect(await AiAtolye.givesTools(), isTrue);
  });

  test(
    'without the tools, the week Folio knows goes with the question',
    () async {
      final office = await AiAssistant.atolyeOffice(_Tools());
      expect(office, contains('<folio_verisi'));
      expect(office, contains('Perşembe 10:00 Asliye Hukuk'));
      expect(office, isNot(contains('tebligatlar')));
      expect(await AiAssistant.atolyeOffice(_Tools(empty: true)), isNull);
      expect(AiPrompts.atolye, contains('<folio_verisi>'));
      expect(AiPrompts.atolyeTools, contains('mcp__folio__'));
    },
  );

  test('a key Atölye took back is forgotten, for "Bağla" again', () async {
    bridge.token = 'yeni';
    await expectLater(
      AiAtolye.agents(),
      throwsA(isA<AtolyeFailure>().having((e) => e.unlinked, 'unlinked', true)),
    );
    expect(await AiAtolye.link(), isNull);
    expect(AiAtolye.linked.value, isFalse);
  });

  test('an error at the end of the turn is the answer\'s failure', () async {
    bridge.reply = (s) => [
      {'ev': 'bitti', 'oturum': s, 'hata': 'kullanım sınırı'},
    ];
    await expectLater(
      AiAtolye.ask('codex', 'Soru'),
      throwsA(
        isA<AtolyeFailure>().having(
          (e) => e.message,
          'message',
          contains('kullanım sınırı'),
        ),
      ),
    );
  });

  test('offered only on a phone with Atölye', () async {
    AiAssistant.phoneForTest = true;
    addTearDown(() => AiAssistant.phoneForTest = null);
    AiAtolye.installedForTest = false;
    await AiAtolye.look();
    expect(AiProvider.offered.where((p) => p.viaAtolye), isEmpty);
    AiAtolye.installedForTest = true;
    await AiAtolye.look();
    expect(AiProvider.offered.where((p) => p.viaAtolye), [
      AiProvider.atolyeClaude,
      AiProvider.atolyeCodex,
    ]);
    expect(AiAtolye.linked.value, isTrue);
    // Not a program of this device; no Folio tools, no pictures.
    expect(AiProvider.atolyeClaude.isProgram, isFalse);
    expect(AiAssistant.takesTools(AiProvider.atolyeClaude), isFalse);
    expect(AiProvider.atolyeCodex.seesPictures, isFalse);
    AiAssistant.phoneForTest = false;
    expect(AiProvider.offered.where((p) => p.viaAtolye), isEmpty);
  });

  testWidgets('a phone\'s settings say nothing of Atölye or the programs '
      'without it', (tester) async {
    AiAssistant.phoneForTest = true;
    addTearDown(() => AiAssistant.phoneForTest = null);
    final told = RegExp(
      'Atölye|Termux|TERMUX|Codex|Claude Code|Antigravity|PROGRAM|Hat\'|Launcher',
    );
    // Turned on, in a folder of the test's own.
    final dir = Directory.systemTemp.createTempSync('folio-ai-ayar-');
    final before = folioSupportGiven;
    folioSupportGiven = dir;
    addTearDown(() {
      folioSupportGiven = before;
      AiSettings.on.value = false;
      dir.deleteSync(recursive: true);
    });
    await tester.runAsync(() async {
      await AiSettings.reload();
      await const AiSettings()
          .copyWith(enabled: true, consentVersion: AiSettings.currentConsent)
          .save();
    });
    Future<void> open({required bool here}) async {
      AiAtolye.installedForTest = here;
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AiSettingsSection(key: ValueKey(here)),
              ),
            ),
          ),
        );
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
          if (find.text('API ANAHTARLARI').evaluate().isNotEmpty) break;
        }
      });
      expect(find.text('API ANAHTARLARI'), findsOne);
    }

    await open(here: false);
    expect(find.textContaining(told), findsNothing);
    await open(here: true);
    expect(find.textContaining('ATÖLYE'), findsOne);
    // Removed while the settings are open: gone on coming back.
    AiAtolye.installedForTest = false;
    await tester.runAsync(() async {
      for (final s in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find.textContaining('ATÖLYE').evaluate().isEmpty) break;
      }
    });
    expect(find.text('API ANAHTARLARI'), findsOne);
    expect(find.textContaining(told), findsNothing);
  });

  test('a document written into the answer goes to the documents', () {
    final (rest, drafts) = aiDraftsIn(
      'İhtarnameyi hazırladım.\n\n```taslak Kira ihtarnamesi\nİHTARNAME\n\n'
      'Ödeyiniz.\n```\n\nTarihleri kontrol edin.',
    );
    expect(drafts.single.title, 'Kira ihtarnamesi');
    expect(drafts.single.text, 'İHTARNAME\n\nÖdeyiniz.');
    expect(rest, 'İhtarnameyi hazırladım.\n\nTarihleri kontrol edin.');
    // Cut before its end: left where it is.
    final (cut, none) = aiDraftsIn('```taslak X\nyarım');
    expect(none, isEmpty);
    expect(cut, '```taslak X\nyarım');
  });
}
