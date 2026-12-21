import 'dart:io';

import 'package:evrak_convert/services/ai/ai_assistant.dart';
import 'package:evrak_convert/services/ai/ai_install.dart';
import 'package:evrak_convert/ui/ai/ai_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the makers’ own scripts, for Windows and for Linux', () {
    expect(
      AiInstall.script('claude', windows: true),
      'https://claude.ai/install.ps1',
    );
    expect(
      AiInstall.script('codex', windows: false),
      'https://chatgpt.com/codex/install.sh',
    );
    expect(
      AiInstall.script('agy', windows: true),
      'https://antigravity.google/cli/install.ps1',
    );
    expect(AiInstall.script('lifeos-magaza'), isNull);
  });

  test('run as the makers say: PowerShell on Windows, bash on Linux', () {
    final windows = AiInstall.command('claude', windows: true);
    expect(windows.first, 'powershell');
    expect(windows.last, endsWith("irm 'https://claude.ai/install.ps1' | iex"));
    expect(windows.last, contains('Tls12'));
    final linux = AiInstall.command('agy', windows: false);
    expect(linux, [
      'bash',
      '-c',
      "set -o pipefail; curl -fsSL "
          "'https://antigravity.google/cli/install.sh' | bash",
    ]);
  });

  test('Linux: the folder put on the PATH once, under \$HOME', () {
    const home = '/home/ece';
    final once = AiInstall.linuxProfile(
      'export EDITOR=nano',
      '/home/ece/.local/bin',
      home: home,
    );
    expect(once, startsWith('export EDITOR=nano\n\n# LifeOS Folio'));
    expect(once, contains(r'export PATH="$HOME/.local/bin:$PATH"'));
    expect(
      AiInstall.linuxProfile(once, '/home/ece/.local/bin', home: home),
      once,
    );
  });

  test('Claude Code older than 2.1.354 is too old for Opus and Sonnet 5.6', () {
    expect(AiInstall.versionIn('2.1.352 (Claude Code)\n'), '2.1.352');
    expect(AiInstall.outdated('claude', '2.1.352'), isTrue);
    expect(AiInstall.outdated('claude', '2.1.354'), isFalse);
    expect(AiInstall.outdated('claude', '2.2.0'), isFalse);
    expect(AiInstall.outdated('claude', '2.1.1000'), isFalse);
    // Not known, or not one Folio needs a version of.
    expect(AiInstall.outdated('claude', null), isFalse);
    expect(AiInstall.outdated('codex', '0.1.0'), isFalse);
  });

  group('the offer to update, before a question', () {
    setUp(resetAiUpdateOffer);
    tearDown(() => AiAssistant.statusesForTest = null);

    Future<void> ask(WidgetTester tester, String version, String model) async {
      AiAssistant.statusesForTest = [
        AiStatus(
          AiProvider.claude,
          path: '/bin/claude',
          signedIn: true,
          version: version,
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => offerAiUpdate(context, AiProvider.claude, model),
              child: const Text('Sor'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Sor'));
      await tester.pumpAndSettle();
    }

    final offer = find.byKey(const ValueKey('ai-update-offer'));

    testWidgets('made once for an old one', (tester) async {
      await ask(tester, '2.1.352', 'opus');
      expect(offer, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-update-later')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sor'));
      await tester.pumpAndSettle();
      expect(offer, findsNothing);
    });

    testWidgets('not for a new one, nor for Haiku', (tester) async {
      await ask(tester, '2.1.354', 'opus');
      expect(offer, findsNothing);
      await ask(tester, '2.1.352', 'haiku');
      expect(offer, findsNothing);
    });
  }, skip: !(Platform.isLinux || Platform.isWindows));
}
