import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';

import '../../models/document_model.dart';
import '../../services/editor/doc_delta_map.dart';
import '../../services/editor/petition_templates.dart';
import '../help/help_button.dart';
import '../../services/platform/app_edition.dart';
import '../../services/platform/app_language.dart';

/// The editor's ribbon tabs (docs/design/editor-serit-taslak.png), after
/// Banaozel's: Giriş holds the writing tools, Hukuk the petition, the case,
/// the signature, the agenda and research; Ekle and Görünüm what is put in
/// a document and how it is looked at.
enum RibbonTab {
  home,
  legal,
  insert,
  view;

  /// LifeOS Ofis keeps the legal tab's research, not its petitions or UYAP:
  /// named for what is left.
  String get label => switch (this) {
    home => AppLanguage.t.tbTabHome,
    legal => AppEdition.isOfis ? AppLanguage.t.tbTabResearch : 'Hukuk',
    insert => AppLanguage.t.tbTabInsert,
    view => AppLanguage.t.tbTabView,
  };
}

/// The tab chosen, shared by the editor and the heading that shows the tabs,
/// and kept while the app runs: the next document opens on it.
final editorRibbonTab = ValueNotifier<RibbonTab>(RibbonTab.home);

/// The ribbons of the tabs, the chosen one shown. A tab once opened is kept
/// built, hidden: the Giriş ribbon alone is more than a thousand widgets,
/// and building it again on every change of tab was what made the change
/// slow. Changing the tab changes only which one is seen.
class RibbonDeck extends StatefulWidget {
  const RibbonDeck({super.key, required this.ribbons});
  final Map<RibbonTab, Widget> ribbons;

  @override
  State<RibbonDeck> createState() => _RibbonDeckState();
}

class _RibbonDeckState extends State<RibbonDeck> {
  final _opened = <RibbonTab>{editorRibbonTab.value};

  @override
  void initState() {
    super.initState();
    editorRibbonTab.addListener(_changed);
  }

  @override
  void dispose() {
    editorRibbonTab.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() => _opened.add(editorRibbonTab.value));

  @override
  Widget build(BuildContext context) {
    final chosen = editorRibbonTab.value;
    return Stack(
      children: [
        for (final tab in RibbonTab.values)
          if (_opened.contains(tab))
            Offstage(
              key: ValueKey(tab),
              offstage: tab != chosen,
              child: TickerMode(
                enabled: tab == chosen,
                child: ExcludeFocus(
                  excluding: tab != chosen,
                  child: widget.ribbons[tab]!,
                ),
              ),
            ),
      ],
    );
  }
}

/// What a ribbon draws from the text, built again only when [selector]'s
/// answer changes (a keystroke alone leaves the Giriş ribbon as it was),
/// and not while its tab is hidden: then once it is shown again.
class RibbonListenableBuilder extends StatefulWidget {
  const RibbonListenableBuilder({
    super.key,
    required this.listenable,
    required this.selector,
    required this.builder,
  });
  final Listenable listenable;
  final Object? Function() selector;
  final WidgetBuilder builder;

  @override
  State<RibbonListenableBuilder> createState() =>
      _RibbonListenableBuilderState();
}

class _RibbonListenableBuilderState extends State<RibbonListenableBuilder> {
  Object? _seen;
  bool _stale = false;
  ValueListenable<TickerModeData>? _shown;

  @override
  void initState() {
    super.initState();
    _seen = widget.selector();
    widget.listenable.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.getValuesNotifier(context);
    if (!identical(shown, _shown)) {
      _shown?.removeListener(_shownChanged);
      _shown = shown..addListener(_shownChanged);
    }
  }

  @override
  void didUpdateWidget(RibbonListenableBuilder old) {
    super.didUpdateWidget(old);
    if (!identical(old.listenable, widget.listenable)) {
      old.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
    _seen = widget.selector();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    _shown?.removeListener(_shownChanged);
    super.dispose();
  }

  void _changed() {
    if (_shown?.value.enabled == false) {
      _stale = true;
      return;
    }
    final now = widget.selector();
    if (now == _seen) return;
    setState(() => _seen = now);
  }

  void _shownChanged() {
    if (_shown?.value.enabled != true || !_stale) return;
    _stale = false;
    _changed();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// The tabs in a heading: the chosen one in the primary colour, underlined.
class EditorRibbonTabs extends StatelessWidget {
  const EditorRibbonTabs({super.key, this.height = 48});
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<RibbonTab>(
      valueListenable: editorRibbonTab,
      builder: (context, chosen, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final tab in RibbonTab.values)
            InkWell(
              key: ValueKey('ribbon-tab-${tab.name}'),
              onTap: () => editorRibbonTab.value = tab,
              child: Container(
                height: height,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: tab == chosen
                          ? scheme.primary
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  tab.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: tab == chosen
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: tab == chosen
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          // The editor's help, at the tabs' height.
          const SizedBox(width: 4),
          SizedBox(
            height: height,
            child: const Center(child: HelpButton(Help.editor, size: 18)),
          ),
        ],
      ),
    );
  }
}

/// The tabs as one button and a menu, where no heading shows them: a phone,
/// a window of the editor alone without its frame.
class RibbonTabPicker extends StatelessWidget {
  const RibbonTabPicker({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<RibbonTab>(
      valueListenable: editorRibbonTab,
      builder: (context, chosen, _) => MenuAnchor(
        menuChildren: [
          for (final tab in RibbonTab.values)
            MenuItemButton(
              key: ValueKey('ribbon-pick-${tab.name}'),
              onPressed: () => editorRibbonTab.value = tab,
              trailingIcon: tab == chosen
                  ? Icon(Icons.check_rounded, size: 18, color: scheme.primary)
                  : const SizedBox(width: 18),
              child: Text(tab.label),
            ),
          // No room for the help's own button here: it is in the menu.
          const Divider(height: 1),
          MenuItemButton(
            key: const ValueKey('ribbon-pick-help'),
            onPressed: () => unawaited(showHelp(context, Help.editor)),
            leadingIcon: const Icon(Icons.help_outline_rounded, size: 18),
            child: Text(context.l.tbHowToUsePage),
          ),
        ],
        builder: (context, menu, _) => MediaQuery.sizeOf(context).width < 600
            // A phone keeps the row's room for its tools: an icon alone.
            ? IconButton(
                key: const ValueKey('ribbon-tab-picker'),
                tooltip: context.l.tbRibbonTip(chosen.label),
                onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                style: IconButton.styleFrom(
                  backgroundColor: scheme.primary.withValues(alpha: .08),
                  foregroundColor: scheme.primary,
                  minimumSize: const Size(32, 32),
                  fixedSize: const Size(32, 32),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.view_week_outlined, size: 18),
              )
            : TextButton(
                key: const ValueKey('ribbon-tab-picker'),
                onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.only(left: 10, right: 4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: scheme.primary.withValues(alpha: .08),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      chosen.label,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Icon(Icons.expand_more_rounded, size: 18),
                  ],
                ),
              ),
      ),
    );
  }
}

// The ribbon's parts, as the Giriş tab draws them: buttons 30 high with a
// 16 px icon and 12 px text, groups of two rows with their name under them.

Widget ribbonButton(
  BuildContext context,
  IconData icon,
  String label,
  VoidCallback? onPressed, {
  bool selected = false,
  String? tooltip,
  Key? key,
  Widget? badge,
}) {
  final scheme = Theme.of(context).colorScheme;
  final button = TextButton.icon(
    key: key,
    onPressed: onPressed,
    icon: Icon(icon, size: 16),
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        ?badge,
      ],
    ),
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 30),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: selected ? scheme.primary : scheme.onSurface,
      iconColor: selected ? scheme.primary : scheme.onSurfaceVariant,
      textStyle: const TextStyle(
        fontFamily: 'Inter',
        fontWeight: FontWeight.w500,
      ),
      backgroundColor: selected ? scheme.primary.withValues(alpha: .12) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
    ),
  );
  return tooltip == null ? button : Tooltip(message: tooltip, child: button);
}

/// A button that opens a menu, a chevron after its name.
Widget ribbonMenu(
  BuildContext context,
  IconData icon,
  String label,
  List<Widget> items, {
  Key? key,
  bool enabled = true,
  String? tooltip,
}) => MenuAnchor(
  menuChildren: items,
  builder: (context, menu, _) => ribbonButton(
    context,
    icon,
    label,
    enabled && items.isNotEmpty
        ? () => menu.isOpen ? menu.close() : menu.open()
        : null,
    key: key,
    tooltip: tooltip,
    badge: Icon(
      Icons.expand_more_rounded,
      size: 15,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  ),
);

/// A tall button, its icon over its name: the ribbon's main actions.
Widget ribbonBigButton(
  BuildContext context,
  IconData icon,
  String label,
  VoidCallback? onPressed, {
  bool primary = false,
  String? tooltip,
  Key? key,
}) {
  final scheme = Theme.of(context).colorScheme;
  final fill = primary ? scheme.primary : Colors.transparent;
  final ink = primary
      ? scheme.onPrimary
      : onPressed == null
      ? scheme.onSurfaceVariant.withValues(alpha: .5)
      : scheme.onSurface;
  final button = Material(
    color: onPressed == null && primary ? fill.withValues(alpha: .4) : fill,
    borderRadius: BorderRadius.circular(6),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(6),
      onTap: onPressed,
      child: SizedBox(
        width: 64,
        height: 64,
        // With large type a two-line name is taller than the button: the
        // icon and name are drawn a little smaller instead of cut off.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 64,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: primary ? ink : scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(fontSize: 11, height: 1.15, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return Tooltip(
    message: tooltip ?? label.replaceAll('\n', ' '),
    child: button,
  );
}

/// A group: its rows, and its name under them.
Widget ribbonGroup(
  BuildContext context,
  String name,
  List<List<Widget>> rows, {
  bool last = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      border: last
          ? null
          : Border(
              right: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: .7),
              ),
            ),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (rows.length == 1)
          SizedBox(
            height: 66,
            child: Row(mainAxisSize: MainAxisSize.min, children: rows.first),
          )
        else
          for (final row in rows.take(2))
            SizedBox(
              height: 33,
              child: Row(mainAxisSize: MainAxisSize.min, children: row),
            ),
        Text(
          name,
          style: TextStyle(
            fontSize: 10,
            height: 1.5,
            letterSpacing: .2,
            color: scheme.onSurfaceVariant.withValues(alpha: .8),
          ),
        ),
      ],
    ),
  );
}

/// The groups in a row, scrolled sideways when the window is narrower than
/// all of them; the "…" menu kept at the right.
Widget ribbonStrip(List<Widget> groups, {Widget? more}) => Row(
  children: [
    Expanded(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: groups),
      ),
    ),
    ?more,
  ],
);

Widget ribbonDivider(BuildContext context) => Container(
  width: 1,
  height: 24,
  margin: const EdgeInsets.symmetric(horizontal: 4),
  color: Theme.of(context).colorScheme.outlineVariant,
);

/// "…": what a short ribbon has no room for.
Widget ribbonMore(String tooltip, List<Widget> items, {Key? key}) => MenuAnchor(
  menuChildren: items,
  builder: (context, menu, _) => IconButton(
    key: key,
    tooltip: tooltip,
    icon: const Icon(Icons.more_horiz, size: 18),
    onPressed: () => menu.isOpen ? menu.close() : menu.open(),
  ),
);

/// The case the document is written for, on the right of the ribbon.
class RibbonCaseChip extends StatelessWidget {
  const RibbonCaseChip({
    super.key,
    required this.court,
    required this.number,
    required this.onPressed,
    this.short = false,
  });
  final String court, number;
  final VoidCallback onPressed;
  final bool short;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final court = this.court.replaceFirst(
      RegExp(r'\s+Mahkemesi$', caseSensitive: false),
      '',
    );
    return Tooltip(
      message: '${this.court} · $number\nUYAP dosya panelini aç',
      child: InkWell(
        key: const ValueKey('ribbon-case-chip'),
        borderRadius: BorderRadius.circular(999),
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 280),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.gavel_rounded,
                size: 15,
                color: Color(0xFF139C8B),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  short ? number : '$court · $number',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The petition's tools, written into the document at the cursor.

/// "07.10.2026".
String todayDotted([DateTime? now]) => dotted(now ?? DateTime.now());

class PetitionTools {
  PetitionTools(this.controller);
  final QuillController controller;

  static const sections = [
    'AÇIKLAMALAR',
    'DELİLLER',
    'HUKUKİ SEBEPLER',
    'HUKUKİ DELİLLER',
    'SONUÇ VE İSTEM',
    'EKLER',
  ];
  static const parties = [
    'DAVACI',
    'DAVALI',
    'SANIK',
    'KATILAN',
    'VEKİLİ',
    'MÜDAFİİ',
    'DOSYA NO',
    'KONU',
  ];
  static const styles = {
    'court': 'Mahkeme başlığı (ortalı, kalın)',
    'section': 'Bölüm başlığı (sola, kalın)',
    'body': 'Gövde (iki yana yaslı)',
    'signature': 'İmza bloğu (sağa)',
    'normal': 'Normal',
  };

  int get _cursor {
    final length = controller.document.length - 1;
    final at = controller.selection.baseOffset;
    return at < 0 || at > length ? length : at;
  }

  bool get empty => controller.document.toPlainText().trim().isEmpty;

  /// [model]'s paragraphs written into the document as they are laid out,
  /// past the editor's typing rules: in place of everything when [replace],
  /// else as paragraphs of their own at the cursor. The cursor then follows
  /// what was written.
  void insert(DocModel model, {bool replace = false}) {
    final written = DocDeltaMap.modeldenDelta(model).delta;
    final length = controller.document.length - 1;
    if (replace) {
      final delta = (Delta()..delete(length)).concat(written);
      controller.compose(
        delta,
        const TextSelection.collapsed(offset: 0),
        ChangeSource.local,
      );
      _cursorTo(written.length);
      return;
    }
    final plain = controller.document.toPlainText();
    final index = _cursor;
    final before = plain.substring(0, index.clamp(0, plain.length));
    final lead = before.isEmpty || before.endsWith('\n') ? 0 : 1;
    var delta = Delta()..retain(index);
    if (lead > 0) delta.insert('\n');
    delta = delta.concat(written);
    controller.compose(
      delta,
      TextSelection.collapsed(offset: index),
      ChangeSource.local,
    );
    _cursorTo(index + lead + written.length);
  }

  /// Compose keeps the cursor where it was, before what it wrote.
  void _cursorTo(int offset) => controller.updateSelection(
    TextSelection.collapsed(
      offset: offset.clamp(0, controller.document.length - 1),
    ),
    ChangeSource.local,
  );

  /// "DAVALI`<TAB`>: ", the colon on the labels' stop; the cursor after it.
  void party(String label) {
    insert(DocModel(blocks: [petitionField(label, '')]));
    _cursorTo(_cursor - 1);
  }

  void date() => insert(
    DocModel(blocks: [petitionLine(todayDotted(), align: DocAlignment.right)]),
  );

  void section(String name) =>
      insert(DocModel(blocks: [petitionHeading(name)]));

  void signature({String role = 'Vekili', String? lawyer}) =>
      insert(DocModel(blocks: petitionSignature(lawyer, DateTime.now(), role)));

  /// A style on the lines chosen.
  void style(String key) {
    switch (key) {
      case 'court':
        controller.formatSelection(Attribute.centerAlignment);
        controller.formatSelection(Attribute.bold);
      case 'section':
        controller.formatSelection(Attribute.leftAlignment);
        controller.formatSelection(Attribute.bold);
      case 'body':
        controller.formatSelection(Attribute.justifyAlignment);
        controller.formatSelection(Attribute.clone(Attribute.bold, null));
      case 'signature':
        controller.formatSelection(Attribute.rightAlignment);
      default:
        controller.formatSelection(Attribute.leftAlignment);
        controller.formatSelection(Attribute.clone(Attribute.bold, null));
    }
  }
}
