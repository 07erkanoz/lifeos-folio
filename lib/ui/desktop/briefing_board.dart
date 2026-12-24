import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/portal/briefing.dart';
import '../agenda/agenda_page.dart' show AgendaColors;

/// What the home page's briefing asks its page to do.
class BriefingHandlers {
  const BriefingHandlers({
    required this.onAction,
    required this.onLine,
    required this.onRead,
    required this.onDone,
  });

  final void Function(BriefingItem item, BriefingAction action) onAction;

  /// A document or a case named under an item opened.
  final void Function(BriefingItem item, BriefingLine line) onLine;

  /// "Okundu say", of one or of all; "Tamamlandı".
  final ValueChanged<List<BriefingItem>> onRead;
  final ValueChanged<BriefingItem> onDone;
}

/// The day in one sentence, its parts opening what they name.
class BriefingSentence extends StatefulWidget {
  const BriefingSentence({
    super.key,
    required this.pieces,
    required this.onItem,
  });

  final List<BriefingPiece> pieces;
  final ValueChanged<String> onItem;

  @override
  State<BriefingSentence> createState() => _BriefingSentenceState();
}

class _BriefingSentenceState extends State<BriefingSentence> {
  final _taps = <TapGestureRecognizer>[];

  void _clear() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final scheme = Theme.of(context).colorScheme;
    TextSpan span(BriefingPiece p) {
      final id = p.item;
      if (id == null) return TextSpan(text: p.text);
      final color = p.urgent ? AgendaColors.deadline : scheme.primary;
      final tap = TapGestureRecognizer()..onTap = () => widget.onItem(id);
      _taps.add(tap);
      return TextSpan(
        text: p.text,
        recognizer: tap,
        mouseCursor: SystemMouseCursors.click,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationColor: color.withValues(alpha: .4),
        ),
      );
    }

    return Text.rich(
      TextSpan(children: [for (final p in widget.pieces) span(p)]),
      key: const ValueKey('briefing-sentence'),
      style: const TextStyle(
        fontSize: 22,
        height: 1.35,
        fontWeight: FontWeight.w600,
        letterSpacing: -.3,
      ),
    );
  }
}

/// The home page's one card: what came from UYAP, the days ahead, and the
/// chosen one read beside them (docs/design/brifing-taslak.html).
class BriefingBoard extends StatefulWidget {
  const BriefingBoard({
    super.key,
    required this.briefing,
    required this.selected,
    required this.onSelect,
    required this.handlers,
    this.loaded = true,
    this.onAgenda,
    this.focusNode,
  });

  final Briefing briefing;

  /// False until it was gathered once: nothing is said to be empty before.
  final bool loaded;
  final VoidCallback? onAgenda;
  final String? selected;
  final ValueChanged<String> onSelect;
  final BriefingHandlers handlers;
  final FocusNode? focusNode;

  @override
  State<BriefingBoard> createState() => _BriefingBoardState();
}

class _BriefingBoardState extends State<BriefingBoard> {
  late final FocusNode _focus = widget.focusNode ?? FocusNode();
  final _rows = <String, GlobalKey>{};

  @override
  void dispose() {
    if (widget.focusNode == null) _focus.dispose();
    super.dispose();
  }

  List<BriefingItem> get _all => [...widget.briefing.items];
  BriefingItem? get _chosen {
    final all = _all;
    return all.where((i) => i.id == widget.selected).firstOrNull ??
        all.firstOrNull;
  }

  void _choose(String id) {
    _focus.requestFocus();
    widget.onSelect(id);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (!_focus.hasPrimaryFocus || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    final chosen = _chosen;
    if (chosen == null) return KeyEventResult.ignored;
    if (step != 0) {
      final all = _all;
      final to = all.indexWhere((i) => i.id == chosen.id) + step;
      if (to < 0 || to >= all.length) return KeyEventResult.handled;
      widget.onSelect(all[to].id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = _rows[all[to].id]?.currentContext;
        if (row != null && row.mounted) {
          Scrollable.ensureVisible(
            row,
            alignmentPolicy: step > 0
                ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
                : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          );
        }
      });
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter &&
        event is KeyDownEvent &&
        chosen.actions.isNotEmpty) {
      widget.handlers.onAction(chosen, chosen.actions.first);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = BorderSide(color: scheme.outlineVariant);
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border.fromBorderSide(line),
          borderRadius: BorderRadius.circular(14),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            if (!widget.loaded) {
              return const Center(child: CircularProgressIndicator());
            }
            final wide = box.maxWidth >= 1040;
            final news = _news(context, few: !wide);
            final days = _days(context);
            Widget scroll(String name, List<Widget> children) =>
                SingleChildScrollView(
                  key: PageStorageKey('briefing-$name'),
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                );
            Widget edged(Widget child) => DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(border: Border(right: line)),
              child: child,
            );
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide) ...[
                  Expanded(flex: 10, child: edged(scroll('news', news))),
                  Expanded(flex: 9, child: edged(scroll('days', days))),
                ] else
                  Expanded(
                    flex: 9,
                    child: edged(
                      scroll('both', [
                        ...news,
                        const Divider(height: 17),
                        ...days,
                      ]),
                    ),
                  ),
                Expanded(flex: wide ? 13 : 11, child: _detail(context)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _quiet(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, height: 1.45, color: AgendaColors.muted),
    ),
  );

  /// How many news stand over the days in the one list of a narrow window,
  /// for today not to be pushed out of sight.
  static const _fewNews = 5;
  bool _allNews = false;

  List<Widget> _news(BuildContext context, {bool few = false}) {
    final b = widget.briefing;
    // Those older than a week stand behind a button; in a narrow window all
    // but a few do.
    final recent = b.recent ?? b.news.length;
    final shown = few && recent > _fewNews + 1 ? _fewNews : recent;
    final cut =
        !_allNews &&
        b.news.length > shown &&
        !b.news.skip(shown).any((i) => i.id == widget.selected);
    final scheme = Theme.of(context).colorScheme;
    final readable = [
      for (final i in b.news)
        if (i.canRead) i,
    ];
    final more = [
      if (b.routine > 0) '${b.routine} tebliğ mazbatası ve makbuz',
      if (b.own > 0) 'sizin gönderdiğiniz ${b.own} evrak',
    ].join(', ');
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 4),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  const Flexible(
                    child: Text(
                      'Yeni gelenler',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (b.news.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      key: const ValueKey('briefing-news-count'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        '$recent',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (readable.length > 1)
              SizedBox.square(
                dimension: 40,
                child: PopupMenuButton<int>(
                  padding: EdgeInsets.zero,
                  key: const ValueKey('briefing-news-menu'),
                  tooltip: 'Yeni gelenler için seçenekler',
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    size: 20,
                    color: AgendaColors.muted,
                  ),
                  onSelected: (_) => widget.handlers.onRead(readable),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      key: const ValueKey('briefing-read-all'),
                      value: 0,
                      child: Text('${readable.length} yeniliği okundu say'),
                    ),
                  ],
                ),
              )
            else
              const SizedBox(height: 40),
          ],
        ),
      ),
      if (recent == 0)
        _quiet(
          b.readAt == null
              ? 'UYAP henüz okunmadı. Bağlandığınızda dosyalarınıza gelen '
                    'evraklar burada görünür.'
              : b.stale
              ? 'Son okumadan bu yana gelenler bilinmiyor. UYAP’ı yenileyince '
                    'burada görünür.'
              : 'Son bir haftada yeni evrak ya da bildirim yok.',
        ),
      if (b.news.isNotEmpty)
        for (final i in cut ? b.news.take(shown) : b.news) _row(context, i),
      if (cut)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('briefing-news-more'),
            onPressed: () => setState(() => _allNews = true),
            child: Text(
              shown < recent
                  ? '${b.news.length - shown} yenilik daha'
                  : 'Bir haftadan eski ${b.news.length - shown} yenilik',
            ),
          ),
        ),
      if (more.isNotEmpty) _quiet('Ayrıca $more geldi.'),
    ];
  }

  List<Widget> _days(BuildContext context) => [
    for (final (n, g) in widget.briefing.groups.indexed) ...[
      Padding(
        padding: EdgeInsets.fromLTRB(12, n == 0 ? 6 : 16, 4, n == 0 ? 4 : 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                g.title,
                style: n == 0
                    ? const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)
                    : TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AgendaColors.muted,
                      ),
              ),
            ),
            if (n == 0)
              SizedBox(
                height: 40,
                child: widget.onAgenda == null
                    ? null
                    : TextButton(
                        key: const ValueKey('briefing-agenda'),
                        onPressed: widget.onAgenda,
                        child: const Text('Ajanda'),
                      ),
              ),
          ],
        ),
      ),
      if (g.items.isEmpty) _quiet(g.empty),
      for (final i in g.items) _row(context, i),
    ],
  ];

  Widget _row(BuildContext context, BriefingItem i) {
    final scheme = Theme.of(context).colorScheme;
    final on = _chosen?.id == i.id;
    final ink = switch (i.tone) {
      BriefingTone.urgent => AgendaColors.deadline,
      BriefingTone.soon => AgendaColors.taskText,
      BriefingTone.plain => scheme.onSurface,
    };
    return Semantics(
      key: _rows[i.id] ??= GlobalKey(),
      selected: on,
      button: true,
      child: Material(
        color: on ? scheme.primary.withValues(alpha: .1) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          key: ValueKey('briefing-item-${i.id}'),
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(9),
          onTap: () => _choose(i.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 70,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      i.when,
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        i.line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AgendaColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detail(BuildContext context) {
    final i = _chosen;
    if (i == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Bugün bekleyen bir şey yok.',
            style: TextStyle(fontSize: 14, color: AgendaColors.muted),
          ),
        ),
      );
    }
    final muted = TextStyle(fontSize: 13, color: AgendaColors.muted);
    final head = muted.copyWith(fontWeight: FontWeight.w600);
    final h = widget.handlers;
    return Column(
      key: ValueKey('briefing-detail-${i.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SelectionArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i.title,
                    style: const TextStyle(
                      fontSize: 19,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.2,
                    ),
                  ),
                  if (i.place.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(i.place, style: muted.copyWith(fontSize: 13.5)),
                  ],
                  if (i.text.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    if (i.heading.isNotEmpty) Text(i.heading, style: head),
                    const SizedBox(height: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Text(
                        i.text,
                        style: const TextStyle(fontSize: 14.5, height: 1.5),
                      ),
                    ),
                  ],
                  if (i.lines.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    if (i.linesTitle.isNotEmpty)
                      Text(i.linesTitle, style: head),
                    const SizedBox(height: 2),
                    for (final l in i.lines) _line(context, i, l),
                  ],
                  if (i.source.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(i.source, style: muted.copyWith(fontSize: 12.5)),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (i.actions.isNotEmpty || i.canRead || i.canFinish)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (n, a) in i.actions.indexed)
                  n == 0
                      ? FilledButton(
                          key: ValueKey('briefing-do-${a.what.name}'),
                          onPressed: () => h.onAction(i, a),
                          child: Text(a.label),
                        )
                      : OutlinedButton(
                          key: ValueKey('briefing-do-${a.what.name}'),
                          onPressed: () => h.onAction(i, a),
                          child: Text(a.label),
                        ),
                if (i.canFinish)
                  OutlinedButton.icon(
                    key: const ValueKey('briefing-done'),
                    onPressed: () => h.onDone(i),
                    icon: const Icon(Icons.check_rounded, size: 17),
                    label: const Text('Tamamlandı'),
                  )
                else if (i.canRead)
                  OutlinedButton.icon(
                    key: const ValueKey('briefing-read'),
                    onPressed: () => h.onRead([i]),
                    icon: const Icon(Icons.check_rounded, size: 17),
                    label: const Text('Okundu say'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _line(BuildContext context, BriefingItem i, BriefingLine l) {
    final opens = l.document != null || l.caseKey != null;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            l.document != null
                ? Icons.description_outlined
                : l.caseKey != null
                ? Icons.folder_outlined
                : Icons.notifications_none_rounded,
            size: 17,
            color: AgendaColors.muted,
          ),
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              l.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                color: opens ? Theme.of(context).colorScheme.primary : null,
              ),
            ),
          ),
          if (l.detail.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text(
              l.detail,
              style: TextStyle(fontSize: 12.5, color: AgendaColors.muted),
            ),
          ],
        ],
      ),
    );
    if (!opens) return row;
    return InkWell(
      key: ValueKey('briefing-line-${l.document ?? l.caseKey}'),
      borderRadius: BorderRadius.circular(6),
      onTap: () => widget.handlers.onLine(i, l),
      child: row,
    );
  }
}
