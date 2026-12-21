import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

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

  /// The name of the Windows rule Folio adds for [exe]: LifeOS Ofis's its
  /// own, so that one's "İzin ver" does not take the other's away.
  static String windowsRule(String exe) =>
      p.windows.basename(exe).toLowerCase().contains('ofis')
      ? 'LifeOS Ofis (Senkron)'
      : 'LifeOS Folio (Senkron)';

  /// Why "İzin ver" did not open the firewall last time, in Windows' own
  /// words when it said any; null when it did, or nothing is known.
  static String? lastProblem;

  /// What Windows' "Gelen tüm bağlantıları engelle" turned off: no rule
  /// lets anything in on that kind of network (`kapali` in the look).
  static bool windowsShieldsUp(Map<String, Object?> look) {
    final shut = _list(look['kapali']).map((s) => '$s').toSet();
    return _windowsKinds(look).any(shut.contains);
  }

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
          return !await _marked(at);
        }
        if (kind == 'firewalld') {
          // Not firewall-cmd: where firewalld's polkit policy is the
          // server's (LifeOS), even reading asks for the administrator's
          // password, at every look. Its files are read by anyone on most
          // systems; where they are not, the mark "İzin ver" left.
          final allowed = await firewalldFilesAllow(at);
          if (allowed != null) return !allowed;
          return !await _marked(at);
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
        final mark = await _mark();
        await mark.parent.create(recursive: true);
        await mark.writeAsString(jsonEncode({'kapi': at}));
        return true;
      }
      if (Platform.isWindows) {
        lastProblem = null;
        // What the administrator's PowerShell did, in a file: its window
        // is hidden and Start-Process says only whether it was approved.
        final said = File(
          p.join(
            Directory.systemTemp.path,
            'folio-guvenlik-duvari-${DateTime.now().microsecondsSinceEpoch}.txt',
          ),
        );
        final inner = base64Encode(
          _utf16(windowsOpen(Platform.resolvedExecutable, said: said.path)),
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
        if (r.exitCode != 0) {
          lastProblem = 'Yönetici onayı verilmedi.';
          return false;
        }
        var report = '';
        try {
          report = (await said.readAsString()).trim();
          await said.delete();
        } catch (_) {}
        if (!await blocks(at: at)) return true;
        lastProblem = await _windowsWhy(report);
        return false;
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
      'windows' => [windowsOpen(Platform.resolvedExecutable)],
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
$shut = @()
Get-NetFirewallProfile | ForEach-Object {
  $on[[string]$_.Name] = ([string]$_.Enabled -eq 'True')
  if ([string]$_.Enabled -eq 'True' -and [string]$_.AllowInboundRules -eq 'False') { $shut += [string]$_.Name }
}
$rules = @(Get-NetFirewallApplicationFilter -All |
  Where-Object { $_.Program -and ([Environment]::ExpandEnvironmentVariables($_.Program) -ieq $exe) } |
  Get-NetFirewallRule |
  Where-Object { [string]$_.Direction -eq 'Inbound' -and [string]$_.Enabled -eq 'True' } |
  ForEach-Object { @{ a = [string]$_.Action; p = [string]$_.Profile } })
@{ ag = $nets; acik = $on; kural = $rules; kapali = $shut } | ConvertTo-Json -Depth 4 -Compress
''';

  /// Whether, by what [_windowsLook] read, Windows keeps the others out of
  /// Folio on a network the computer is on: there the firewall is on, and
  /// a rule blocks Folio or none lets it in (Windows lets nothing in by
  /// default).
  @visibleForTesting
  static bool windowsBlocks(Map<String, Object?> look) {
    if (windowsShieldsUp(look)) return true;
    final rules = [
      for (final r in _list(look['kural']))
        if (r is Map) (action: '${r['a']}', profile: '${r['p']}'),
    ];
    bool covers(String profile, String kind) =>
        profile == 'Any' || profile.split(', ').contains(kind);
    for (final kind in _windowsKinds(look)) {
      final here = rules.where((r) => covers(r.profile, kind));
      if (here.any((r) => r.action == 'Block')) return true;
      if (!here.any((r) => r.action == 'Allow')) return true;
    }
    return false;
  }

  static List<Object?> _list(Object? v) =>
      v is List ? v : (v == null ? [] : [v]);

  /// The kinds of network the computer is on (Domain, Private, Public)
  /// where the firewall is on, by what [_windowsLook] read.
  static Iterable<String> _windowsKinds(Map<String, Object?> look) {
    final on = look['acik'] is Map ? look['acik'] as Map : const {};
    return {
      for (final net in _list(look['ag']))
        switch ('$net') {
          'DomainAuthenticated' => 'Domain',
          'Private' => 'Private',
          _ => 'Public',
        },
    }.where((kind) => on[kind] != false);
  }

  /// Why the firewall still keeps the others out after the administrator
  /// approved: "Gelen tüm bağlantıları engelle", or what Windows said when
  /// the rule was added ([report], from the administrator's PowerShell).
  static Future<String> _windowsWhy(String report) async {
    try {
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
      final json = jsonDecode('${r.stdout}'.trim());
      if (json is Map && windowsShieldsUp(json.cast<String, Object?>())) {
        return windowsShieldsUpText;
      }
    } catch (_) {}
    return windowsReportText(report);
  }

  /// What the person is told when Windows turns away all that comes in.
  static const windowsShieldsUpText =
      'Windows bu ağda gelen tüm bağlantıları engelliyor; izin verilen '
      'uygulamalar da bağlanamaz. Windows Güvenliği › Güvenlik duvarı ve ağ '
      'koruması › bağlı ağ › “Gelen tüm bağlantıları engeller” kutusunu '
      'kapatın.';

  /// [report], as the administrator's PowerShell wrote it ("tamam", or
  /// "hata: …" and Windows' words), told to the person.
  @visibleForTesting
  static String windowsReportText(String report) {
    if (report.isEmpty) {
      return 'Yönetici onayından sonra Windows’tan yanıt gelmedi; kural '
          'eklenemedi. Bir virüs programı güvenlik duvarını yönetiyorsa '
          'Folio’ya orada izin verin.';
    }
    final said = report
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.startsWith('hata: '))
        .map((l) => l.substring(6))
        .toSet()
        .join(' ');
    if (said.isEmpty) {
      return 'Kural eklendi ama Windows hâlâ engelliyor. Bir virüs programı '
          'ya da kurumunuzun ayarları güvenlik duvarını yönetiyor olabilir.';
    }
    return 'Windows: $said';
  }

  /// The administrator's PowerShell for [exe]: Windows' own "engelle" rules
  /// on Folio and Folio's earlier rule taken off (a block wins over any
  /// allow), and Folio let in from the local subnet on every kind of
  /// network. What it did written to [said]: "tamam", and "hata: …" for
  /// what Windows refused.
  @visibleForTesting
  static String windowsOpen(String exe, {String? said}) {
    final path = exe.replaceAll("'", "''");
    final name = windowsRule(exe);
    return [
      "\$exe = '$path'",
      '\$errs = @()',
      'Get-NetFirewallApplicationFilter -All | Where-Object { \$_.Program -and '
          '([Environment]::ExpandEnvironmentVariables(\$_.Program) -ieq \$exe) } '
          '| Get-NetFirewallRule | Where-Object { [string]\$_.Direction -eq '
          "'Inbound' -and ([string]\$_.Action -eq 'Block' -or "
          "\$_.DisplayName -eq '$name') } "
          '| Remove-NetFirewallRule -ErrorAction SilentlyContinue '
          '-ErrorVariable +errs',
      'try { ${windowsRuleCommand(exe)} -ErrorAction Stop | Out-Null; '
          "\$done = 'tamam' } catch { \$errs += \$_ }",
      if (said != null)
        '@(\$done) + @(\$errs | ForEach-Object { \'hata: \' + '
            '(\$_.Exception.Message -replace \'\\s+\', \' \') }) '
            "| Set-Content -Encoding UTF8 -Path '${said.replaceAll("'", "''")}'",
    ].join('\n');
  }

  /// The one rule Folio adds on Windows.
  @visibleForTesting
  static String windowsRuleCommand(String exe) =>
      "New-NetFirewallRule -DisplayName '${windowsRule(exe)}' "
      "-Direction Inbound -Action Allow "
      "-Program '${exe.replaceAll("'", "''")}' -Profile Any "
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

  /// Kept once the Linux firewall was opened from Folio, with the port it
  /// was opened for: ufw's rules, and firewalld's files on some systems,
  /// cannot be read without the administrator. A hint only, for Folio to
  /// say no more; it opens nothing.
  static Future<File> _mark() async => File(
    p.join((await folioSupportDirectory()).path, 'guvenlik_duvari.json'),
  );

  /// Whether "İzin ver" opened the firewall for [at].
  static Future<bool> _marked(int at) async {
    try {
      final mark = await _mark();
      if (!await mark.exists()) return false;
      final kept = jsonDecode(await mark.readAsString());
      return kept is Map && kept['kapi'] == at;
    } catch (_) {
      return false;
    }
  }

  /// Whether firewalld's own files under [root] let TCP in on [at] in its
  /// default zone: the zone's ports, its services, a rule that accepts
  /// either (LifeOS's, from the local networks), or a zone that takes
  /// everything. What the administrator set (/etc/firewalld) before what
  /// came with firewalld (/usr/lib/firewalld). Null when they cannot be
  /// read: then it cannot be told without the administrator.
  @visibleForTesting
  static Future<bool?> firewalldFilesAllow(int at, {String root = '/'}) async {
    Future<String?> read(String path) async {
      try {
        final file = File(p.join(root, path));
        return await file.exists() ? await file.readAsString() : null;
      } catch (_) {
        return null;
      }
    }

    Future<String?> either(String kind, String name) async =>
        await read('etc/firewalld/$kind/$name.xml') ??
        await read('usr/lib/firewalld/$kind/$name.xml');

    final conf = await read('etc/firewalld/firewalld.conf');
    final named = conf == null
        ? null
        : RegExp(
            r'^\s*DefaultZone\s*=\s*(\S+)\s*$',
            multiLine: true,
          ).firstMatch(conf)?[1];
    final zone = await either('zones', named ?? 'public');
    if (zone == null) return null;
    final services = <String, String?>{};
    for (final name in firewalldZoneServices(zone)) {
      services[name] = await either('services', name);
    }
    return firewalldZoneAllows(zone, at, service: (name) => services[name]);
  }

  /// The services a firewalld zone file names, on its own or in its rules.
  @visibleForTesting
  static Set<String> firewalldZoneServices(String zone) {
    try {
      return {
        for (final s in XmlDocument.parse(zone).findAllElements('service'))
          ?s.getAttribute('name'),
      };
    } catch (_) {
      return const {};
    }
  }

  /// Whether the firewalld zone file [zone] lets TCP in on [at]; [service]
  /// gives a service's file by its name, null when there is none.
  @visibleForTesting
  static bool firewalldZoneAllows(
    String zone,
    int at, {
    required String? Function(String name) service,
  }) {
    final XmlElement root;
    try {
      root = XmlDocument.parse(zone).rootElement;
    } catch (_) {
      return false;
    }
    if (root.getAttribute('target')?.toUpperCase() == 'ACCEPT') return true;

    bool portCovers(XmlElement port) {
      if (port.getAttribute('protocol')?.toLowerCase() != 'tcp') return false;
      return firewalldAllows('${port.getAttribute('port')}/tcp', at);
    }

    bool serviceCovers(XmlElement element) {
      final name = element.getAttribute('name');
      final file = name == null ? null : service(name);
      if (file == null) return false;
      try {
        return XmlDocument.parse(file).rootElement
            .findElements('port')
            .any(portCovers);
      } catch (_) {
        return false;
      }
    }

    if (root.findElements('port').any(portCovers)) return true;
    if (root.findElements('service').any(serviceCovers)) return true;
    for (final rule in root.findElements('rule')) {
      if (rule.findElements('accept').isEmpty) continue;
      if (rule.findElements('port').any(portCovers) ||
          rule.findElements('service').any(serviceCovers)) {
        return true;
      }
    }
    return false;
  }

  /// PowerShell's -EncodedCommand is UTF-16LE.
  static List<int> _utf16(String text) => [
    for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
  ];
}
