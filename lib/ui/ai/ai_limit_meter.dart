import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/ai/ai_assistant.dart';
import '../../services/ai/ai_atolye.dart';
import '../../services/ai/ai_limits.dart';

/// What is left of the lawyer's Claude Code or Codex subscription, small
/// beside the send button: two rings, the inner the five hours', the outer
/// the week's, each as full as what is left. Pressed, it says how much is
/// left of each and when it starts again. Nothing for a service asked with
/// an API key, nor for a program that has not said.
class AiLimitMeter extends StatefulWidget {
  const AiLimitMeter({super.key, required this.provider});

  final AiProvider? provider;

  @override
  State<AiLimitMeter> createState() => _AiLimitMeterState();
}

class _AiLimitMeterState extends State<AiLimitMeter> {
  final _menu = MenuController();

  @override
  void initState() {
    super.initState();
    AiLimits.shown.addListener(_changed);
    AiAtolye.quotas.addListener(_atolye);
    _look();
  }

  @override
  void didUpdateWidget(AiLimitMeter old) {
    super.didUpdateWidget(old);
    if (old.provider != widget.provider) _look();
  }

  @override
  void dispose() {
    AiLimits.shown.removeListener(_changed);
    AiAtolye.quotas.removeListener(_atolye);
    super.dispose();
  }

  void _look() {
    if (widget.provider case final p? when AiLimits.counts(p)) {
      unawaited(AiLimits.refresh(p));
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _atolye() => AiLimits.fromAtolye(AiAtolye.quotas.value);

  /// Green with much left, amber when it runs low, red near the end.
  static Color tone(double left, ColorScheme scheme) => left > .5
      ? const Color(0xFF1E9E6A)
      : left > .2
      ? const Color(0xFFE0A100)
      : scheme.error;

  static String _when(DateTime at) {
    final now = DateTime.now();
    final d = at.difference(now);
    String two(int v) => v.toString().padLeft(2, '0');
    final clock = '${two(at.hour)}:${two(at.minute)}';
    if (d.isNegative) return 'yenilenmiş olmalı';
    if (d.inHours < 24) {
      final h = d.inHours;
      final m = d.inMinutes % 60;
      return '${h > 0 ? '$h sa ' : ''}$m dk sonra ($clock)';
    }
    const days = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
    return '${days[at.weekday - 1]} ${at.day}.${two(at.month)} $clock';
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    if (!AiLimits.counts(provider)) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final windows = AiLimits.shown.value[provider!] ?? const [];
    final least = windows.isEmpty
        ? null
        : windows.map((w) => w.left).reduce(math.min);
    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(-200, 6),
      style: MenuStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      menuChildren: [_details(provider, windows, scheme)],
      child: Tooltip(
        message: least == null
            ? 'Kalan kullanım'
            : 'Kalan kullanım: %${(least * 100).round()}',
        child: InkResponse(
          key: const ValueKey('ai-limit-meter'),
          radius: 18,
          onTap: () {
            if (_menu.isOpen) {
              _menu.close();
            } else {
              unawaited(AiLimits.refresh(provider));
              _menu.open();
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: SizedBox.square(
              dimension: 22,
              child: CustomPaint(
                painter: _Rings(
                  inner: windows.isEmpty ? null : windows.first.left,
                  outer: windows.length < 2 ? null : windows.last.left,
                  track: scheme.outlineVariant.withValues(alpha: .55),
                  scheme: scheme,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _details(
    AiProvider provider,
    List<AiLimitWindow> windows,
    ColorScheme scheme,
  ) {
    final read = AiLimits.readAt(provider);
    return SizedBox(
      width: 260,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
        child: Column(
          key: const ValueKey('ai-limit-details'),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${provider.label} · kalan kullanım',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (windows.isEmpty)
              Text(
                'Okunuyor…',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            for (final w in windows) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(w.name, style: const TextStyle(fontSize: 12.5)),
                  ),
                  Text(
                    '%${(w.left * 100).round()} kaldı',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tone(w.left, scheme),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: w.left,
                  minHeight: 6,
                  color: tone(w.left, scheme),
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
              if (w.resets case final at?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Yenilenme: ${_when(at)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    read == null
                        ? 'Aboneliğinizden harcamadan okunur.'
                        : 'Okundu: ${read.hour.toString().padLeft(2, '0')}:'
                              '${read.minute.toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('ai-limit-refresh'),
                  tooltip: 'Yeniden oku',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  onPressed: () =>
                      unawaited(AiLimits.refresh(provider, force: true)),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The two rings: what is left of each window, from the top clockwise.
class _Rings extends CustomPainter {
  _Rings({
    required this.inner,
    required this.outer,
    required this.track,
    required this.scheme,
  });

  final double? inner, outer;
  final Color track;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    void ring(double radius, double? left, double width) {
      final rect = Rect.fromCircle(center: c, radius: radius);
      canvas.drawArc(
        rect,
        0,
        2 * math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = track,
      );
      if (left == null || left <= 0) return;
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * left,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..color = _AiLimitMeterState.tone(left, scheme),
      );
    }

    final r = size.shortestSide / 2;
    ring(r - 1.6, outer, 3);
    ring(r - 6.4, inner, 3);
  }

  @override
  bool shouldRepaint(_Rings old) =>
      old.inner != inner || old.outer != outer || old.track != track;
}
