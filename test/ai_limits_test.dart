import 'package:evrak_convert/services/ai/ai_assistant.dart';
import 'package:evrak_convert/services/ai/ai_limits.dart';
import 'package:evrak_convert/ui/ai/ai_limit_meter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    AiLimits.fetchForTest = null;
    AiLimits.shown.value = const {};
  });

  test('Claude\'s /usage read: the five hours\' and the week\'s', () {
    final now = DateTime(2026, 12, 2, 10);
    final w = AiLimits.claudeUsage(
      'Current session: 34% used · resets Dec 2, 1:20pm (Europe/Istanbul)\n'
      'Current week (all models): 12% used · resets Dec 8, 4pm (Europe/Istanbul)\n'
      'Current week (Fable): 0% used · resets Dec 8, 4pm',
      now,
    );
    expect(w.map((x) => x.name), ['5 saatlik', 'Haftalık']);
    expect(w.first.left, closeTo(.66, 1e-9));
    expect(w.first.resets, DateTime(2026, 12, 2, 13, 20));
    expect(w.last.resets, DateTime(2026, 12, 8, 16));
    // Early January read at the end of December is next year's.
    final late = AiLimits.claudeUsage(
      'Current week (all models): 50% used · resets Jan 2, 9am',
      DateTime(2026, 12, 30),
    );
    expect(late.single.resets, DateTime(2027, 1, 2, 9));
  });

  test('Codex\'s and Atölye\'s windows', () {
    final codex = AiLimits.codexLimits({
      'primary': {
        'usedPercent': 3,
        'windowDurationMins': 300,
        'resetsAt': 1796210780,
      },
      'secondary': {'usedPercent': 0, 'windowDurationMins': 10080},
    });
    expect(codex.map((x) => x.name), ['5 saatlik', 'Haftalık']);
    expect(codex.first.used, closeTo(.03, 1e-9));
    expect(codex.first.resets?.millisecondsSinceEpoch, 1796210780000);
    final atolye = AiLimits.atolyeWindows([
      {'ad': '5 saat', 'kullanim': 42},
      {'ad': 'hafta', 'kullanim': 100, 'sifirlanma': 1796797580},
    ]);
    expect(atolye.map((x) => x.name), ['5 saatlik', 'Haftalık']);
    expect(atolye.last.left, 0);
  });

  test('what a program says as it answers is kept', () {
    AiLimits.heard(
      AiProvider.claude,
      const AiQuota({'five_hour': .2, 'seven_day': .9}),
    );
    final w = AiLimits.shown.value[AiProvider.claude]!;
    expect(w.first.left, closeTo(.8, 1e-9));
    expect(w.last.left, closeTo(.1, 1e-9));
    // A key's service has no allowance to show.
    AiLimits.heard(AiProvider.anthropic, const AiQuota({'five_hour': .2}));
    expect(AiLimits.shown.value.containsKey(AiProvider.anthropic), isFalse);
  });

  testWidgets('the meter: none for a key, the windows left once pressed', (
    tester,
  ) async {
    AiLimits.fetchForTest = (p) async => const [
      AiLimitWindow('5 saatlik', .25),
      AiLimitWindow('Haftalık', .6),
    ];
    Widget at(AiProvider p) => MaterialApp(
      home: Scaffold(
        body: Center(child: AiLimitMeter(provider: p)),
      ),
    );
    await tester.pumpWidget(at(AiProvider.anthropic));
    expect(find.byKey(const ValueKey('ai-limit-meter')), findsNothing);
    await tester.pumpWidget(at(AiProvider.codex));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-limit-meter')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-limit-meter')));
    await tester.pumpAndSettle();
    expect(find.text('%75 kaldı'), findsOneWidget);
    expect(find.text('%40 kaldı'), findsOneWidget);
    expect(find.text('Codex (ChatGPT) · kalan kullanım'), findsOneWidget);
  });
}
