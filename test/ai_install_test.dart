import 'package:flutter_test/flutter_test.dart';

import 'package:evrak_convert/services/ai/ai_install.dart';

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
}
