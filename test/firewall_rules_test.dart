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
}
