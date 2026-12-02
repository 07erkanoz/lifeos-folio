import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;

import 'ai_assistant.dart';
import 'ai_atolye.dart';

/// One window of a subscription's allowance: the five hours' or the
/// week's, how much of it is used (0 to 1) and when it starts again.
class AiLimitWindow {
  const AiLimitWindow(this.name, this.used, {this.resets});

  /// "5 saatlik", "Haftalık".
  final String name;
  final double used;
  final DateTime? resets;

  double get left => (1 - used).clamp(0.0, 1.0);
}

/// What is left of the lawyer's own subscription with Claude Code and
/// Codex, on this computer or on the phone through Atölye: read without
/// spending any of it (Claude's `/usage`, Codex's `account/rateLimits/read`)
/// and as the programs tell it while they answer. A service asked with an
/// API key has no such allowance: none is shown for it.
abstract final class AiLimits {
  /// Each program's windows, the five hours' first; absent until read.
  static final shown = ValueNotifier<Map<AiProvider, List<AiLimitWindow>>>(
    const {},
  );

  /// When each was last read.
  static final _read = <AiProvider, DateTime>{};
  static final _reading = <AiProvider, Future<void>>{};

  /// Not read again sooner than this, unless asked to.
  static const fresh = Duration(minutes: 5);

  /// Whether [provider] has an allowance to show.
  static bool counts(AiProvider? provider) =>
      provider == AiProvider.claude ||
      provider == AiProvider.codex ||
      (provider?.viaAtolye ?? false);

  static DateTime? readAt(AiProvider provider) => _read[provider];

  static void _set(AiProvider provider, List<AiLimitWindow> windows) {
    if (windows.isEmpty) return;
    _read[provider] = DateTime.now();
    shown.value = {...shown.value, provider: windows};
  }

  /// [provider]'s windows read again, when they are older than [fresh] or
  /// [force]d.
  static Future<void> refresh(AiProvider provider, {bool force = false}) {
    if (!counts(provider)) return Future.value();
    final at = _read[provider];
    if (!force && at != null && DateTime.now().difference(at) < fresh) {
      return Future.value();
    }
    return _reading[provider] ??= () async {
      try {
        _set(provider, await _fetch(provider));
      } catch (_) {
        // Not read: the meter keeps what it had.
      } finally {
        _reading.remove(provider);
      }
    }();
  }

  /// How a test reads them, in place of the programs.
  @visibleForTesting
  static Future<List<AiLimitWindow>> Function(AiProvider provider)?
  fetchForTest;

  static Future<List<AiLimitWindow>> _fetch(AiProvider provider) async {
    if (fetchForTest case final f?) return f(provider);
    // A test runs no real program unless it says how ([fetchForTest]).
    if (Platform.environment.containsKey('FLUTTER_TEST')) return const [];
    switch (provider) {
      case AiProvider.claude:
        return _claude();
      case AiProvider.codex:
        return _codex();
      case AiProvider.atolyeClaude:
      case AiProvider.atolyeCodex:
        await AiAtolye.agents();
        return atolyeWindows(AiAtolye.quotas.value[provider.atolyeAgent]);
      default:
        return const [];
    }
  }

  /// What a program said as it answered (Claude's rate-limit events).
  static void heard(AiProvider provider, AiQuota quota) {
    if (!counts(provider)) return;
    _set(provider, [
      for (final key in const ['five_hour', 'seven_day'])
        if (quota.used[key] case final used?)
          AiLimitWindow(_names[key]!, used, resets: quota.resets[key]),
    ]);
  }

  /// What Atölye said of its programs: as it greets Folio, and after a turn.
  static void fromAtolye(Map<String, Object?> quotas) {
    for (final p in const [AiProvider.atolyeClaude, AiProvider.atolyeCodex]) {
      if (quotas.containsKey(p.atolyeAgent)) {
        _set(p, atolyeWindows(quotas[p.atolyeAgent]));
      }
    }
  }

  static const _names = {'five_hour': '5 saatlik', 'seven_day': 'Haftalık'};

  static Future<List<AiLimitWindow>> _claude() async {
    final path = AiAssistant.find('claude');
    if (path == null) return const [];
    final folder = await Directory.systemTemp.createTemp('folio-kullanim-');
    try {
      // A command of the program's own: nothing is asked of the model.
      final r = await Process.run(
        path,
        ['-p', '/usage', '--no-session-persistence', '--output-format', 'json'],
        workingDirectory: folder.path,
        environment: AiAssistant.environment(),
      ).timeout(const Duration(seconds: 60));
      var text = '${r.stdout}';
      try {
        final json = jsonDecode(text);
        if (json is Map && json['result'] is String) text = json['result'];
      } catch (_) {}
      return claudeUsage(text, DateTime.now());
    } finally {
      unawaited(
        folder.delete(recursive: true).then<void>((_) {}, onError: (_) {}),
      );
    }
  }

  /// Claude's `/usage`: "Current session: 34% used · resets Dec 2, 1:20pm"
  /// and "Current week (all models): 12% used · resets Dec 8, 4pm".
  @visibleForTesting
  static List<AiLimitWindow> claudeUsage(String text, DateTime now) => [
    for (final (pattern, name) in const [
      (r'Current session:\s*(\d+)%[^\n]*', '5 saatlik'),
      (r'Current week \(all models\):\s*(\d+)%[^\n]*', 'Haftalık'),
    ])
      if (RegExp(pattern).firstMatch(text) case final m?)
        AiLimitWindow(
          name,
          int.parse(m[1]!) / 100,
          resets: _resetsIn(m[0]!, now),
        ),
  ];

  static const _months = {
    'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6, //
    'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
  };

  /// "resets Dec 8, 4pm", "resets 1:20pm": in this computer's time.
  static DateTime? _resetsIn(String line, DateTime now) {
    final m = RegExp(
      r'resets (?:([A-Z][a-z]{2}) (\d{1,2}),? )?(\d{1,2})(?::(\d{2}))?\s*(am|pm)',
    ).firstMatch(line);
    if (m == null) return null;
    var hour = int.parse(m[3]!) % 12;
    if (m[5] == 'pm') hour += 12;
    final minute = int.tryParse(m[4] ?? '') ?? 0;
    final month = _months[m[1]];
    if (month == null) {
      var at = DateTime(now.year, now.month, now.day, hour, minute);
      if (at.isBefore(now)) at = at.add(const Duration(days: 1));
      return at;
    }
    var at = DateTime(now.year, month, int.parse(m[2]!), hour, minute);
    // "Jan 2" read on 30 December is next year's.
    if (at.isBefore(now.subtract(const Duration(days: 1)))) {
      at = DateTime(now.year + 1, month, int.parse(m[2]!), hour, minute);
    }
    return at;
  }

  static Future<List<AiLimitWindow>> _codex() async {
    final path = AiAssistant.find('codex');
    if (path == null) return const [];
    final process = await Process.start(path, [
      'app-server',
    ], environment: AiAssistant.environment());
    try {
      final answer = Completer<Map<Object?, Object?>>();
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            try {
              final j = jsonDecode(line);
              if (j is Map && j['id'] == 2 && !answer.isCompleted) {
                answer.complete(j);
              }
            } catch (_) {}
          }, onError: (Object _) {});
      process.stderr.listen((_) {}, onError: (Object _) {});
      for (final m in [
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {
            'clientInfo': {'name': 'folio', 'version': '1'},
          },
        },
        {'jsonrpc': '2.0', 'method': 'initialized'},
        {'jsonrpc': '2.0', 'id': 2, 'method': 'account/rateLimits/read'},
      ]) {
        process.stdin.writeln(jsonEncode(m));
      }
      await process.stdin.flush();
      final got = await answer.future.timeout(const Duration(seconds: 30));
      final result = got['result'];
      return codexLimits(result is Map ? result['rateLimits'] : null);
    } finally {
      AiAssistant.stop(process);
    }
  }

  /// Codex's limits: "primary" the five hours', "secondary" the week's.
  @visibleForTesting
  static List<AiLimitWindow> codexLimits(Object? limits) => [
    if (limits is Map)
      for (final key in const ['primary', 'secondary'])
        if (limits[key] case final Map w when w['usedPercent'] is num)
          AiLimitWindow(
            switch (w['windowDurationMins']) {
              300 => '5 saatlik',
              10080 => 'Haftalık',
              final num m => '${m ~/ 60} saatlik',
              _ => key == 'primary' ? '5 saatlik' : 'Haftalık',
            },
            (w['usedPercent'] as num) / 100,
            resets: w['resetsAt'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (w['resetsAt'] as num).toInt() * 1000,
                  )
                : null,
          ),
  ];

  /// Atölye's windows: [{ad: "5 saat"|"hafta", kullanim: 42, sifirlanma?}].
  @visibleForTesting
  static List<AiLimitWindow> atolyeWindows(Object? list) => [
    if (list is List)
      for (final w in list)
        if (w is Map && w['kullanim'] is num)
          AiLimitWindow(
            switch (w['ad']) {
              '5 saat' => '5 saatlik',
              'hafta' => 'Haftalık',
              final a => '$a',
            },
            (w['kullanim'] as num) / 100,
            resets: w['sifirlanma'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (w['sifirlanma'] as num).toInt() * 1000,
                  )
                : null,
          ),
  ];
}
