import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../platform/app_directories.dart';

/// The computer's firewall, as it stands between Folio and the person's
/// phone or the office: whether it keeps them out, and "İzin ver".
///
/// Linux: ufw or firewalld, opened from the local networks only through
/// the system's own password window (pkexec). Windows: the rules on
/// Folio's program for the network the computer is on (a Wi‑Fi Windows
/// calls Ortak lets nothing in unless Folio may be reached there), opened
/// with one administrator's approval, from the local subnet only. Mac: the
/// application firewall, Folio let in with the administrator's password.
///
/// Every command here is fixed words; the only thing put into one is the
/// path of Folio's own program.
class OfficeFirewall {
  OfficeFirewall._();

  /// The ufw rules' local networks: the office's and the home's, never all
  /// of the internet.
  static const _local = ['10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16'];

  /// The name of the Windows rule Folio adds.
  static const windowsRule = 'LifeOS Folio (Senkron)';

  static const _socketfilterfw =
      '/usr/libexec/ApplicationFirewall/socketfilterfw';

  /// Which Linux firewall runs: 'ufw', 'firewalld', or null.
  static Future<String?> _linuxKind() async {
    for (final kind in const ['ufw', 'firewalld']) {
      try {
        final r = await Process.run('systemctl', ['is-active', kind]);
        if ('${r.stdout}'.trim() == 'active') return kind;
      } catch (_) {}
    }
    return null;
  }

  /// Whether the firewall keeps the person's other devices from reaching
  /// Folio on [at]. False whenever it cannot be told: Folio says nothing
  /// rather than something wrong.
  static Future<bool> blocks({required int at}) async {
    try {
      if (Platform.isLinux) {
        final kind = await _linuxKind();
        if (kind == 'ufw') {
          // ufw's rules cannot be read without the administrator.
          final mark = await _mark();
          if (await mark.exists()) {
            final kept = jsonDecode(await mark.readAsString());
            if (kept is Map && kept['kapi'] == at) return false;
          }
          return true;
        }
        if (kind == 'firewalld') {
          final r = await Process.run('firewall-cmd', ['--list-ports']);
          if (r.exitCode != 0) return false;
          return !firewalldAllows('${r.stdout}', at);
        }
        return false;
      }
      if (Platform.isWindows) {
        final r = await Process.run(
          'powershell',
          [
            '-NoProfile',
            '-NonInteractive',
            '-ExecutionPolicy',
            'Bypass',
            '-Command',
            _windowsLook,
          ],
          environment: {'FOLIO_EXE': Platform.resolvedExecutable},
        );
        if (r.exitCode != 0) return false;
        final json = jsonDecode('${r.stdout}'.trim());
        return json is Map && windowsBlocks(json.cast<String, Object?>());
      }
      if (Platform.isMacOS) {
        Future<String> said(List<String> args) async {
          final r = await Process.run(_socketfilterfw, args);
          return '${r.stdout}${r.stderr}';
        }

        return macBlocks(
          state: await said(['--getglobalstate']),
          blockAll: await said(['--getblockall']),
          app: await said(['--getappblocked', macApp]),
        );
      }
    } catch (_) {}
    return false;
  }

  /// "İzin ver": the system's own window for the administrator, then the
  /// rules that let the person's devices in on [at]. True when they were
  /// added and the firewall lets them in now.
  static Future<bool> open({required int at}) async {
    try {
      if (Platform.isLinux) {
        final kind = await _linuxKind();
        if (kind == null) return false;
        final r = await Process.run('pkexec', [
          'sh',
          '-c',
          rules(at, kind: kind).join(' && '),
        ]);
        if (r.exitCode != 0) return false;
        if (kind == 'ufw') {
          final mark = await _mark();
          await mark.parent.create(recursive: true);
          await mark.writeAsString(jsonEncode({'kapi': at}));
        }
        return true;
      }
      if (Platform.isWindows) {
        final inner = base64Encode(
          _utf16(windowsOpen(Platform.resolvedExecutable)),
        );
        // Start-Process -Verb RunAs: Windows' own approval window (UAC).
        // Refused there, Start-Process fails and so does this.
        final r = await Process.run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          "Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden "
              "-ArgumentList '-NoProfile -ExecutionPolicy Bypass "
              "-EncodedCommand $inner'",
        ]);
        if (r.exitCode != 0) return false;
        return !await blocks(at: at);
      }
      if (Platform.isMacOS) {
        final app = macApp.replaceAll("'", "'\\''");
        final script = [
          "$_socketfilterfw --add '$app'",
          "$_socketfilterfw --unblockapp '$app'",
        ].join(' ; ');
        // The administrator's password, in the Mac's own window.
        final r = await Process.run('osascript', [
          '-e',
          'do shell script "${script.replaceAll('"', '\\"')}" '
              'with administrator privileges',
        ]);
        if (r.exitCode != 0) return false;
        return !await blocks(at: at);
      }
    } catch (_) {}
    return false;
  }

  /// What "İzin ver" does, to be typed by whoever manages the computer
  /// should its window not be at hand: as the administrator (sudo on
  /// Linux and the Mac, an administrator's PowerShell on Windows).
  static List<String> rules(int at, {String? kind}) {
    final os = kind ?? _platform;
    return switch (os) {
      'firewalld' => [
        'firewall-cmd --permanent --add-port=$at/tcp',
        'firewall-cmd --permanent --add-service=mdns',
        'firewall-cmd --reload',
      ],
      'windows' => [windowsRuleCommand(Platform.resolvedExecutable)],
      'macos' => [
        "$_socketfilterfw --add '$macApp'",
        "$_socketfilterfw --unblockapp '$macApp'",
      ],
      _ => [
        for (final net in _local) ...[
          'ufw allow from $net to any port $at proto tcp',
          'ufw allow from $net to any port 5353 proto udp',
        ],
      ],
    };
  }

  static String get _platform => Platform.isWindows
      ? 'windows'
      : Platform.isMacOS
      ? 'macos'
      : 'ufw';

  /// The Linux firewall the rules are for, read again when shown.
  static Future<String?> linuxKind() =>
      Platform.isLinux ? _linuxKind() : Future.value(null);

  /// Whether firewalld's `--list-ports` (as `47900/tcp 1025-65535/udp`)
  /// lets TCP in on [at].
  @visibleForTesting
  static bool firewalldAllows(String ports, int at) {
    for (final spec in ports.split(RegExp(r'\s+'))) {
      final m = RegExp(r'^(\d+)(?:-(\d+))?/tcp$').firstMatch(spec.trim());
      if (m == null) continue;
      final from = int.parse(m[1]!), to = int.parse(m[2] ?? m[1]!);
      if (from <= at && at <= to) return true;
    }
    return false;
  }

  /// Reads, as anyone may, the networks the computer is on, whether the
  /// firewall is on for each kind, and the inbound rules on Folio's
  /// program (its path in FOLIO_EXE). Windows writes a rule's path with
  /// %USERPROFILE% and the like, and in any case: both compared expanded
  /// and without regard to case.
  static const _windowsLook = r'''
$ErrorActionPreference = 'SilentlyContinue'
$exe = $env:FOLIO_EXE
$nets = @(Get-NetConnectionProfile | ForEach-Object { [string]$_.NetworkCategory })
$on = @{}
Get-NetFirewallProfile | ForEach-Object { $on[[string]$_.Name] = ([string]$_.Enabled -eq 'True') }
$rules = @(Get-NetFirewallApplicationFilter -All |
  Where-Object { $_.Program -and ([Environment]::ExpandEnvironmentVariables($_.Program) -ieq $exe) } |
  Get-NetFirewallRule |
  Where-Object { [string]$_.Direction -eq 'Inbound' -and [string]$_.Enabled -eq 'True' } |
  ForEach-Object { @{ a = [string]$_.Action; p = [string]$_.Profile } })
@{ ag = $nets; acik = $on; kural = $rules } | ConvertTo-Json -Depth 4 -Compress
''';

  /// Whether, by what [_windowsLook] read, Windows keeps the others out of
  /// Folio on a network the computer is on: there the firewall is on, and
  /// a rule blocks Folio or none lets it in (Windows lets nothing in by
  /// default).
  @visibleForTesting
  static bool windowsBlocks(Map<String, Object?> look) {
    List<Object?> list(Object? v) => v is List ? v : (v == null ? [] : [v]);
    final nets = list(look['ag']).map((n) => '$n').toList();
    final on = look['acik'] is Map ? look['acik'] as Map : const {};
    final rules = [
      for (final r in list(look['kural']))
        if (r is Map) (action: '${r['a']}', profile: '${r['p']}'),
    ];
    bool covers(String profile, String kind) =>
        profile == 'Any' || profile.split(', ').contains(kind);
    for (final net in nets) {
      final kind = switch (net) {
        'DomainAuthenticated' => 'Domain',
        'Private' => 'Private',
        _ => 'Public',
      };
      if (on[kind] == false) continue;
      final here = rules.where((r) => covers(r.profile, kind));
      if (here.any((r) => r.action == 'Block')) return true;
      if (!here.any((r) => r.action == 'Allow')) return true;
    }
    return false;
  }

  /// The administrator's PowerShell for [exe]: Windows' own "engelle" rules
  /// on Folio taken off (a block wins over any allow), and Folio let in
  /// from the local subnet on every kind of network.
  @visibleForTesting
  static String windowsOpen(String exe) {
    final path = exe.replaceAll("'", "''");
    return [
      "\$exe = '$path'",
      'Get-NetFirewallApplicationFilter -All | Where-Object { \$_.Program -and '
          '([Environment]::ExpandEnvironmentVariables(\$_.Program) -ieq \$exe) } '
          '| Get-NetFirewallRule | Where-Object { [string]\$_.Direction -eq '
          "'Inbound' -and [string]\$_.Action -eq 'Block' } "
          '| Remove-NetFirewallRule',
      "Remove-NetFirewallRule -DisplayName '$windowsRule' "
          '-ErrorAction SilentlyContinue',
      windowsRuleCommand(exe),
    ].join('\n');
  }

  /// The one rule Folio adds on Windows.
  @visibleForTesting
  static String windowsRuleCommand(String exe) =>
      "New-NetFirewallRule -DisplayName '$windowsRule' -Direction Inbound "
      "-Action Allow -Program '${exe.replaceAll("'", "''")}' -Profile Any "
      '-RemoteAddress LocalSubnet';

  /// Whether the Mac's application firewall keeps others out of Folio:
  /// on, and blocking all that comes in, or Folio.
  @visibleForTesting
  static bool macBlocks({
    required String state,
    required String blockAll,
    required String app,
  }) {
    final enabled =
        RegExp(r'State = [12]').hasMatch(state) ||
        state.contains('Firewall is enabled');
    if (!enabled) return false;
    if (blockAll.contains('enabled') && !blockAll.contains('disabled')) {
      return true;
    }
    return app.contains('blocked');
  }

  /// Whether the Mac's firewall turns away all that comes in: only the
  /// person can change that, in the system's settings.
  static Future<bool> macBlocksAll() async {
    if (!Platform.isMacOS) return false;
    try {
      final r = await Process.run(_socketfilterfw, ['--getblockall']);
      final said = '${r.stdout}';
      return said.contains('enabled') && !said.contains('disabled');
    } catch (_) {
      return false;
    }
  }

  /// Folio's .app on a Mac: three folders above its program.
  static String get macApp =>
      p.dirname(p.dirname(p.dirname(Platform.resolvedExecutable)));

  /// Kept once ufw was opened from Folio, with the port it was opened for:
  /// its rules cannot be read without the administrator. A hint only, for
  /// Folio to say no more; it opens nothing.
  static Future<File> _mark() async => File(
    p.join((await folioSupportDirectory()).path, 'guvenlik_duvari.json'),
  );

  /// PowerShell's -EncodedCommand is UTF-16LE.
  static List<int> _utf16(String text) => [
    for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
  ];
}
