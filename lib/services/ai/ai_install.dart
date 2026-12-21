import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// An AI program installed by Folio as its maker tells a person to: in
/// PowerShell on Windows (`irm … | iex`), in a shell on Linux (`curl … |
/// bash`). No administrator, no Node, no terminal. Its folder then put on
/// the person's own PATH, so that it is found in a terminal too.
///
/// Only the makers' own scripts, at fixed addresses; nothing of the
/// person's goes into a command.
abstract final class AiInstall {
  /// The maker's install script for [command]: PowerShell's for
  /// [windows], the shell's otherwise; null for one Folio does not install.
  static String? script(String command, {bool? windows}) {
    final base = switch (command) {
      'claude' => 'https://claude.ai/install',
      'codex' => 'https://chatgpt.com/codex/install',
      'agy' => 'https://antigravity.google/cli/install',
      _ => null,
    };
    if (base == null) return null;
    return (windows ?? Platform.isWindows) ? '$base.ps1' : '$base.sh';
  }

  /// The oldest version of a program that runs the models Folio asks it
  /// for: Claude Code's `opus` and `sonnet` lead to Opus 5.6 and Sonnet 5.6
  /// from 2.1.354 on, to 5.5 before it.
  static const minimum = {'claude': '2.1.354'};

  /// The version in what a program says of itself ("2.1.354 (Claude Code)").
  static String? versionIn(String said) =>
      RegExp(r'\d+\.\d+\.\d+').firstMatch(said)?[0];

  /// [a] against [b], number by number.
  static int compare(String a, String b) {
    final x = a.split('.').map(int.parse).toList();
    final y = b.split('.').map(int.parse).toList();
    for (var i = 0; i < 3; i++) {
      if (x[i] != y[i]) return x[i].compareTo(y[i]);
    }
    return 0;
  }

  /// Whether [version] of [command] is older than [minimum]; one that is
  /// not known is not said to be.
  static bool outdated(String command, String? version) {
    final least = minimum[command];
    return least != null && version != null && compare(version, least) < 0;
  }

  /// Whether Folio installs [command] itself on this computer.
  static bool offers(String command) =>
      (Platform.isWindows || Platform.isLinux) && script(command) != null;

  /// What installs [command]: PowerShell with TLS 1.2 (Windows PowerShell
  /// 5.1 may not use it unasked), or bash with curl.
  static List<String> command(String command, {bool? windows}) {
    final url = script(command, windows: windows)!;
    if (windows ?? Platform.isWindows) {
      return [
        'powershell',
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        '[Net.ServicePointManager]::SecurityProtocol = '
            '[Net.ServicePointManager]::SecurityProtocol -bor '
            '[Net.SecurityProtocolType]::Tls12; '
            "\$ProgressPreference = 'SilentlyContinue'; "
            "irm '$url' | iex",
      ];
    }
    return ['bash', '-c', "set -o pipefail; curl -fsSL '$url' | bash"];
  }

  /// On Windows, Windows' own programs before the PATH's: Codex's script
  /// unpacks with `tar`, and Git's (its usr\bin on the PATH) takes `C:` for
  /// a computer to reach.
  static Map<String, String>? _windowsFirst() {
    if (!Platform.isWindows) return null;
    final env = Platform.environment;
    final key = env.keys.firstWhere(
      (k) => k.toUpperCase() == 'PATH',
      orElse: () => 'Path',
    );
    final root = env['SystemRoot'] ?? env['SYSTEMROOT'] ?? r'C:\Windows';
    return {
      key: [
        p.windows.join(root, 'System32'),
        p.windows.join(root, 'System32', 'WindowsPowerShell', 'v1.0'),
        env[key] ?? '',
      ].join(';'),
    };
  }

  /// Nothing asked on the way: Codex's script would ask whether to change
  /// the PATH, which Folio does itself.
  static const _quiet = {'CODEX_NON_INTERACTIVE': '1'};

  /// Runs the maker's script for [command], each line it says given to
  /// [said]; true when it ended well. [stop] ends it early.
  static Future<bool> run(
    String command, {
    required void Function(String line) said,
    Completer<void>? stop,
  }) async {
    final run = AiInstall.command(command);
    final process = await Process.start(
      run.first,
      run.skip(1).toList(),
      environment: {..._quiet, ...?_windowsFirst()},
    );
    unawaited(process.stdin.close().catchError((Object _) {}));
    unawaited(
      stop?.future.then((_) {
        if (Platform.isWindows) {
          Process.run('taskkill', ['/T', '/F', '/PID', '${process.pid}']);
        } else {
          process.kill();
        }
      }),
    );
    final clean = RegExp(r'\x1B\[[0-9;?]*[A-Za-z]');
    void each(String line) {
      final text = line.replaceAll(clean, '').trim();
      if (text.isNotEmpty) said(text);
    }

    final reading = Future.wait([
      process.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach(each),
      process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach(each),
    ]);
    final exit = await process.exitCode;
    await reading;
    return exit == 0;
  }

  /// [program] started in a window of its own, for a sign-in only it asks
  /// for (Antigravity's, the first time it is run: it opens the browser).
  /// False when no terminal was found.
  static Future<bool> openInTerminal(String program) async {
    try {
      if (Platform.isWindows) {
        // `start` takes its first quoted word as the window's title.
        await Process.start('cmd.exe', [
          '/c',
          'start',
          'Yapay zeka girisi',
          program,
        ], mode: ProcessStartMode.detached);
        return true;
      }
      for (final (terminal, run) in const [
        ('x-terminal-emulator', '-e'),
        ('gnome-terminal', '--'),
        ('konsole', '-e'),
        ('xfce4-terminal', '-x'),
        ('kgx', '--'),
        ('kitty', ''),
        ('alacritty', '-e'),
        ('foot', ''),
        ('xterm', '-e'),
      ]) {
        final which = await Process.run('which', [terminal]);
        if (which.exitCode != 0) continue;
        await Process.start(terminal, [
          if (run.isNotEmpty) run,
          program,
        ], mode: ProcessStartMode.detached);
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// [folder] on the person's own PATH: on Windows the user's (HKCU), not
  /// Windows' for all, and the open windows told, so that a terminal
  /// opened now finds it too; on Linux in the shell's start files, unless
  /// the PATH has it already. True when it is there.
  static Future<bool> onPath(String folder) async {
    if (!Platform.isWindows) return _linuxOnPath(folder);
    final r = await Process.run(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        _onPath,
      ],
      environment: {'FOLIO_KLASOR': folder},
    );
    return r.exitCode == 0 && '${r.stdout}'.trim().endsWith('tamam');
  }

  /// Adds FOLIO_KLASOR to the user's PATH once, as Windows keeps it
  /// (unexpanded, `%USERPROFILE%` left as it is), then tells the open
  /// windows the environment changed (WM_SETTINGCHANGE).
  static const _onPath = r'''
$ErrorActionPreference = 'Stop'
$dir = $env:FOLIO_KLASOR.TrimEnd('\')
$key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
$old = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
$have = @($old -split ';' | Where-Object { $_ } | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') })
if ($have -notcontains $dir) {
  $new = if ($old) { $old.TrimEnd(';') + ';' + $dir } else { $dir }
  $kind = if ($old -match '%') { [Microsoft.Win32.RegistryValueKind]::ExpandString } else { [Microsoft.Win32.RegistryValueKind]::String }
  $key.SetValue('Path', $new, $kind)
  Add-Type -Namespace Folio -Name Win -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern System.IntPtr SendMessageTimeout(System.IntPtr h, uint m, System.UIntPtr w, string l, uint f, uint t, out System.UIntPtr r);'
  $r = [UIntPtr]::Zero
  [void][Folio.Win]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$r)
}
'tamam'
''';

  /// The folder of [program], as [onPath] takes it.
  static String folderOf(String program) =>
      Platform.isWindows ? p.windows.dirname(program) : p.dirname(program);

  static Future<bool> _linuxOnPath(String folder) async {
    final env = Platform.environment;
    final dirs = (env['PATH'] ?? '').split(':');
    if (dirs.contains(folder)) return true;
    final home = env['HOME'] ?? '';
    if (home.isEmpty) return false;
    try {
      for (final name in const ['.profile', '.bashrc', '.zshrc']) {
        final file = File(p.join(home, name));
        // .profile always; the others where the person has them.
        if (name != '.profile' && !await file.exists()) continue;
        final had = await file.exists() ? await file.readAsString() : '';
        final updated = linuxProfile(had, folder, home: home);
        if (updated != had) await file.writeAsString(updated);
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// [text], a shell start file, with [folder] put on the PATH once, in
  /// lines marked as Folio's (`$HOME` for the home folder).
  static String linuxProfile(
    String text,
    String folder, {
    required String home,
  }) {
    const mark = '# LifeOS Folio: yapay zekâ programları';
    final shown = folder.startsWith('$home/')
        ? '\$HOME${folder.substring(home.length)}'
        : folder;
    final line =
        'case ":\$PATH:" in *":$shown:"*) ;; '
        '*) export PATH="$shown:\$PATH" ;; esac';
    if (text.contains(line)) return text;
    final gap = text.isEmpty || text.endsWith('\n') ? '' : '\n';
    return '$text$gap\n$mark\n$line\n';
  }
}
