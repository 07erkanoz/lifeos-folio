import 'dart:io';

import 'package:evrak_convert/services/office/office_firewall.dart';
import 'package:evrak_convert/services/office/office_network.dart';
import 'package:evrak_convert/ui/office/qr_pairing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the firewall is opened from the local networks only, on Folio’s port',
    () {
      final rules = OfficeNetwork.firewallRules(48001);
      expect(rules, hasLength(6));
      for (final r in rules) {
        expect(
          r,
          matches(
            RegExp(
              r'^ufw allow from (10\.0\.0\.0/8|172\.16\.0\.0/12|192\.168\.0\.0/16) '
              r'to any port (48001 proto tcp|5353 proto udp)$',
            ),
          ),
        );
      }
    },
  );

  test('firewalld: Folio’s port let in alone or within a range', () {
    expect(OfficeFirewall.firewalldAllows('47900/tcp', 47900), isTrue);
    expect(
      OfficeFirewall.firewalldAllows('1025-65535/tcp 1025-65535/udp', 47900),
      isTrue,
    );
    expect(OfficeFirewall.firewalldAllows('47900/udp 22/tcp', 47900), isFalse);
    expect(OfficeFirewall.firewalldAllows('', 47900), isFalse);
    expect(
      OfficeNetwork.firewallRules(47900, kind: 'firewalld'),
      contains('firewall-cmd --permanent --add-port=47900/tcp'),
    );
  });

  group('Windows', () {
    Map<String, Object?> look(List<String> nets, List<Map> rules) => {
      'ag': nets,
      'acik': {'Domain': true, 'Private': true, 'Public': true},
      'kural': rules,
    };

    test('on a Wi‑Fi Windows calls Ortak, allowed on Özel only: kept out', () {
      expect(
        OfficeFirewall.windowsBlocks(
          look(
            ['Public'],
            [
              {'a': 'Allow', 'p': 'Private'},
              {'a': 'Block', 'p': 'Public'},
            ],
          ),
        ),
        isTrue,
      );
    });

    test('no rule at all: kept out, Windows letting nothing in', () {
      expect(OfficeFirewall.windowsBlocks(look(['Private'], [])), isTrue);
    });

    test('allowed where the computer is: let in', () {
      expect(
        OfficeFirewall.windowsBlocks(
          look(
            ['Private'],
            [
              {'a': 'Allow', 'p': 'Domain, Private'},
            ],
          ),
        ),
        isFalse,
      );
      expect(
        OfficeFirewall.windowsBlocks(
          look(
            ['Public', 'DomainAuthenticated'],
            [
              {'a': 'Allow', 'p': 'Any'},
            ],
          ),
        ),
        isFalse,
      );
    });

    test('a block wins over an allow', () {
      expect(
        OfficeFirewall.windowsBlocks(
          look(
            ['Private'],
            [
              {'a': 'Allow', 'p': 'Any'},
              {'a': 'Block', 'p': 'Private'},
            ],
          ),
        ),
        isTrue,
      );
    });

    test('the firewall off on that network: nothing to say', () {
      expect(
        OfficeFirewall.windowsBlocks({
          'ag': 'Public',
          'acik': {'Public': false},
          'kural': null,
        }),
        isFalse,
      );
    });

    test('İzin ver: Windows’ blocks off, Folio let in from the subnet', () {
      final script = OfficeFirewall.windowsOpen(
        r"C:\Users\O'Brien\AppData\Local\Programs\LifeOS Folio\lifeos_folio.exe",
      );
      expect(script, contains("\$exe = 'C:\\Users\\O''Brien"));
      expect(script, contains('Remove-NetFirewallRule'));
      expect(script, contains("[string]\$_.Action -eq 'Block'"));
      expect(
        script,
        contains(
          "New-NetFirewallRule -DisplayName 'LifeOS Folio (Senkron)' "
          '-Direction Inbound -Action Allow',
        ),
      );
      expect(script, contains('-RemoteAddress LocalSubnet'));
    });

    test('LifeOS Ofis has a rule of its own: one’s İzin ver keeps the '
        'other’s', () {
      const folio =
          r'C:\Users\Ece\AppData\Local\Programs\LifeOS Folio\lifeos_folio.exe';
      const ofis =
          r'C:\Users\Ece\AppData\Local\Programs\LifeOS Ofis\lifeos_ofis.exe';
      expect(OfficeFirewall.windowsRule(folio), 'LifeOS Folio (Senkron)');
      expect(OfficeFirewall.windowsRule(ofis), 'LifeOS Ofis (Senkron)');
      final script = OfficeFirewall.windowsOpen(ofis);
      expect(script, contains("-DisplayName 'LifeOS Ofis (Senkron)'"));
      expect(script, isNot(contains('LifeOS Folio (Senkron)')));
      // Only rules on its own program are taken off, by name too.
      expect(script, isNot(contains('Remove-NetFirewallRule -DisplayName')));
    });

    test('what the administrator’s PowerShell did is written down', () {
      final script = OfficeFirewall.windowsOpen(
        r'C:\Folio\lifeos_folio.exe',
        said: r"C:\Users\O'Brien\AppData\Local\Temp\folio.txt",
      );
      expect(script, contains('-ErrorAction Stop'));
      expect(script, contains("'hata: '"));
      expect(
        script,
        contains(r"Set-Content -Encoding UTF8 -Path 'C:\Users\O''Brien"),
      );
      expect(
        OfficeFirewall.windowsReportText(
          'hata: Erişim engellendi.\nhata: Erişim engellendi.',
        ),
        'Windows: Erişim engellendi.',
      );
      expect(
        OfficeFirewall.windowsReportText('tamam'),
        contains('virüs programı'),
      );
      expect(OfficeFirewall.windowsReportText(''), contains('yanıt gelmedi'));
    });

    test('“Gelen tüm bağlantıları engelle” on that network: kept out, an '
        'allow rule or not', () {
      final allowed = look(
        ['Public'],
        [
          {'a': 'Allow', 'p': 'Any'},
        ],
      );
      expect(OfficeFirewall.windowsBlocks(allowed), isFalse);
      expect(
        OfficeFirewall.windowsBlocks({...allowed, 'kapali': 'Public'}),
        isTrue,
      );
      expect(
        OfficeFirewall.windowsShieldsUp({
          ...allowed,
          'kapali': ['Private'],
        }),
        isFalse,
      );
    });

    testWidgets('the note says why and offers İzin ver', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: FirewallNote(os: 'windows')),
        ),
      );
      expect(find.textContaining('Ortak ağ'), findsOneWidget);
      expect(find.byKey(const ValueKey('firewall-open')), findsOneWidget);
    });
  });

  test('Mac: the application firewall, on and blocking Folio or all', () {
    const on = 'Firewall is enabled. (State = 1)';
    const off = 'Firewall is disabled. (State = 0)';
    const allOff = 'Firewall has block all state set to disabled.';
    const allOn = 'Firewall has block all state set to enabled.';
    const allowed =
        'The application is permitted to receive incoming '
        'connections.';
    const blocked =
        'The application is blocked from receiving incoming '
        'connections.';
    expect(
      OfficeFirewall.macBlocks(state: off, blockAll: allOn, app: blocked),
      isFalse,
    );
    expect(
      OfficeFirewall.macBlocks(state: on, blockAll: allOff, app: allowed),
      isFalse,
    );
    expect(
      OfficeFirewall.macBlocks(state: on, blockAll: allOff, app: blocked),
      isTrue,
    );
    expect(
      OfficeFirewall.macBlocks(state: on, blockAll: allOn, app: allowed),
      isTrue,
    );
  });

  group('firewalld, read from its files without the administrator', () {
    const lifeos = '<service><port protocol="tcp" port="47900"/></service>';
    const mdns = '<service><port protocol="udp" port="5353"/></service>';
    String? services(String name) =>
        {'lifeos-folio': lifeos, 'mdns': mdns}[name];
    bool allows(String zone) =>
        OfficeFirewall.firewalldZoneAllows(zone, 47900, service: services);

    test('a port of the zone, alone or within a range, over TCP', () {
      expect(
        allows('<zone><port port="47900" protocol="tcp"/></zone>'),
        isTrue,
      );
      expect(
        allows('<zone><port protocol="tcp" port="40000-50000"/></zone>'),
        isTrue,
      );
      expect(
        allows('<zone><port port="47900" protocol="udp"/></zone>'),
        isFalse,
      );
      expect(allows('<zone><port port="22" protocol="tcp"/></zone>'), isFalse);
    });

    test('a service of the zone whose file has the port', () {
      expect(allows('<zone><service name="lifeos-folio"/></zone>'), isTrue);
      expect(allows('<zone><service name="mdns"/></zone>'), isFalse);
      expect(allows('<zone><service name="yok"/></zone>'), isFalse);
    });

    test('LifeOS\'s rules: the local networks accepted for the service', () {
      const zone = '''
<zone>
  <service name="mdns"/>
  <rule family="ipv4">
    <source address="192.168.0.0/16"/>
    <service name="lifeos-folio"/>
    <accept/>
  </rule>
</zone>''';
      expect(allows(zone), isTrue);
      expect(OfficeFirewall.firewalldZoneServices(zone), {
        'mdns',
        'lifeos-folio',
      });
      // A rule that drops or rejects lets nothing in.
      expect(
        allows(
          '<zone><rule><service name="lifeos-folio"/><reject/></rule></zone>',
        ),
        isFalse,
      );
    });

    test('a zone that takes everything; a broken file lets nothing in', () {
      expect(allows('<zone target="ACCEPT"/>'), isTrue);
      expect(allows('<zone target="DROP"/>'), isFalse);
      expect(allows('<zone'), isFalse);
    });

    test('the default zone, the administrator\'s files before firewalld\'s; '
        'none to read, it cannot be told', () async {
      final root = Directory.systemTemp.createTempSync('folio_firewalld_');
      addTearDown(() => root.deleteSync(recursive: true));
      void write(String path, String text) => (File(
        '${root.path}/$path',
      )..createSync(recursive: true)).writeAsStringSync(text);

      expect(
        await OfficeFirewall.firewalldFilesAllow(47900, root: root.path),
        isNull,
      );

      write('etc/firewalld/firewalld.conf', '# x\nDefaultZone=home\n');
      write('usr/lib/firewalld/zones/home.xml', '<zone/>');
      write(
        'usr/lib/firewalld/zones/public.xml',
        '<zone><port port="47900" protocol="tcp"/></zone>',
      );
      expect(
        await OfficeFirewall.firewalldFilesAllow(47900, root: root.path),
        isFalse,
      );

      write(
        'etc/firewalld/zones/home.xml',
        '<zone><service name="lifeos-folio"/></zone>',
      );
      write('usr/lib/firewalld/services/lifeos-folio.xml', lifeos);
      expect(
        await OfficeFirewall.firewalldFilesAllow(47900, root: root.path),
        isTrue,
      );
      // The administrator's copy of a service wins over firewalld's.
      write('etc/firewalld/services/lifeos-folio.xml', mdns);
      expect(
        await OfficeFirewall.firewalldFilesAllow(47900, root: root.path),
        isFalse,
      );
    });
  });

  test('this computer\'s own firewalld files are read without a password '
      'window', () async {
    // Read only: on a machine without firewalld this is null, and no
    // command is run either way.
    final allowed = await OfficeFirewall.firewalldFilesAllow(47900);
    expect(allowed, anyOf(isNull, isTrue, isFalse));
  });
}
