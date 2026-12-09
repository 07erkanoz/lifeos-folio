import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../models/evrak_file.dart';
import '../../services/platform/app_language.dart';
import '../../services/signing/imz_file.dart';
import '../theme/theme_controller.dart';
import '../widgets/default_viewer_dialog.dart';
import '../widgets/folio_about_dialog.dart';
import '../widgets/language_button.dart';
import '../widgets/notice.dart';

/// LifeOS Ofis's own colours, its icon's (assets/branding/lifeos_ofis.png):
/// navy and orange, not Folio's blue (docs/design/ofis-mobil-taslak.png).
abstract final class OfisColors {
  static const navy = Color(0xFF2E4A75);
  static const orange = Color(0xFFE8873A);
  static const word = Color(0xFF2B6CD6);
  static const pdf = Color(0xFFD2453B);
  static const muted = Color(0xFF6E7686);

  /// A document's badge: its kind's colour behind its extension.
  static Color of(EvrakFormat format) => switch (format) {
    EvrakFormat.pdf => pdf,
    EvrakFormat.docx || EvrakFormat.doc || EvrakFormat.odt => word,
    EvrakFormat.udf => navy,
    _ => muted,
  };
}

/// "DOCX", "PDF", "İMZ": what a document is, on its badge.
String ofisBadge(BuildContext context, String path) => ImzFile.isImz(path)
    ? context.l.ofisImzBadge
    : EvrakFile.fromPath(path).format.defaultExtension.toUpperCase();

/// A document's kind as a coloured badge, as the lists and sheets show it.
class OfisBadge extends StatelessWidget {
  const OfisBadge({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 44,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(9),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ),
  );
}

/// "LifeOS Ofis", its word Ofis in orange, beside its mark.
class OfisBrand extends StatelessWidget {
  const OfisBrand({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          'assets/branding/lifeos_ofis.png',
          width: 30,
          height: 30,
          errorBuilder: (_, _, _) => const SizedBox(width: 30, height: 30),
        ),
      ),
      const SizedBox(width: 10),
      Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: 'LifeOS '),
            TextSpan(
              text: 'Ofis',
              style: TextStyle(color: OfisColors.orange),
            ),
          ],
        ),
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ],
  );
}

/// LifeOS Ofis's first page on a phone (docs/design/ofis-mobil-taslak.png,
/// 1): three ways in — open, scan, new — the tools most used under them,
/// then the documents opened last, which the field above narrows.
class OfisPhoneHome extends StatefulWidget {
  const OfisPhoneHome({
    super.key,
    required this.recent,
    required this.onOpen,
    required this.onNew,
    required this.onOpenFile,
    required this.onForget,
    required this.onShare,
    required this.onTools,
    required this.onMakePdf,
    required this.onSettings,
    this.onScan,
    this.onLive,
  });

  final List<EvrakFile> recent;
  final VoidCallback onOpen;
  final VoidCallback onNew;
  final ValueChanged<String> onOpenFile;

  /// Takes a document off the list; the file stays where it is.
  final ValueChanged<String> onForget;
  final ValueChanged<String> onShare;
  final VoidCallback onTools;

  /// Pictures and PDFs made one PDF: Birleştir, Resimlerden PDF.
  final VoidCallback onMakePdf;
  final VoidCallback onSettings;

  /// Camera to PDF; null where the phone has no scanner.
  final VoidCallback? onScan;
  final VoidCallback? onLive;

  @override
  State<OfisPhoneHome> createState() => _OfisPhoneHomeState();
}

class _OfisPhoneHomeState extends State<OfisPhoneHome> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String when(BuildContext context, DateTime t) {
    final now = DateTime.now();
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(t.year, t.month, t.day)).inDays;
    final clock =
        '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
    if (days <= 0) return context.l.whenToday(clock);
    if (days == 1) return context.l.whenYesterday(clock);
    if (days < 7) return context.l.whenDaysAgo(days);
    return '${t.day}.${t.month.toString().padLeft(2, '0')}.${t.year}';
  }

  static DateTime? _modified(String path) {
    try {
      return File(path).lastModifiedSync();
    } catch (_) {
      return null;
    }
  }

  List<EvrakFile> get _shown {
    final query = _search.text.trim().toLowerCase();
    return [
      for (final f in widget.recent)
        if (query.isEmpty || p.basename(f.path).toLowerCase().contains(query))
          f,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _shown;
    return Scaffold(
      key: const ValueKey('ofis-phone-home'),
      appBar: AppBar(
        titleSpacing: 16,
        title: const OfisBrand(),
        actions: [
          IconButton(
            key: const ValueKey('ofis-phone-settings'),
            tooltip: context.l.ofisSettings,
            onPressed: widget.onSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              TextField(
                key: const ValueKey('ofis-phone-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: context.l.ofisPhoneSearch,
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide(color: scheme.outlineVariant),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide(color: scheme.outlineVariant),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _Door(
                      key: const ValueKey('ofis-phone-open'),
                      icon: Icons.folder_open_rounded,
                      title: context.l.ofisOpen,
                      detail: context.l.ofisPhoneOpenDetail,
                      fill: OfisColors.navy,
                      onTap: widget.onOpen,
                    ),
                  ),
                  if (widget.onScan case final scan?) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _Door(
                        key: const ValueKey('ofis-phone-scan'),
                        icon: Icons.document_scanner_outlined,
                        title: context.l.ofisScan,
                        detail: context.l.ofisScanDetail,
                        fill: OfisColors.orange,
                        onTap: scan,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Door(
                      key: const ValueKey('ofis-phone-new'),
                      icon: Icons.add_rounded,
                      title: context.l.ofisNew,
                      detail: context.l.ofisPhoneNewDetail,
                      onTap: widget.onNew,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // On one line where they fit, on two where not: none hidden.
              Wrap(
                runSpacing: 6,
                children: [
                  _Chip(
                    key: const ValueKey('ofis-phone-merge'),
                    icon: Icons.call_merge_rounded,
                    label: context.l.ofisToolMerge,
                    onTap: widget.onMakePdf,
                  ),
                  _Chip(
                    key: const ValueKey('ofis-phone-tools'),
                    icon: Icons.handyman_outlined,
                    label: context.l.ofisAllTools,
                    onTap: widget.onTools,
                    strong: true,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 8),
                child: Text(
                  context.l.ofisRecent,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .9,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    context.l.ofisRecentEmpty,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                )
              else
                for (final f in shown.take(30)) _row(context, f),
              if (widget.onLive case final live?) ...[
                const SizedBox(height: 8),
                _LiveCard(onTap: live),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, EvrakFile f) {
    final scheme = Theme.of(context).colorScheme;
    final modified = _modified(f.path);
    final folder = p.basename(p.dirname(f.path));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          key: ValueKey('ofis-recent-${f.path}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => widget.onOpenFile(f.path),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
            child: Row(
              children: [
                OfisBadge(
                  label: ofisBadge(context, f.path),
                  color: OfisColors.of(f.format),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.basename(f.path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          if (modified != null) when(context, modified),
                          if (folder.isNotEmpty && folder != '.') folder,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  key: ValueKey('ofis-recent-menu-${f.path}'),
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                  onSelected: (action) => switch (action) {
                    'share' => widget.onShare(f.path),
                    _ => widget.onForget(f.path),
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'share',
                      child: Text(context.l.ofisShare),
                    ),
                    PopupMenuItem(
                      value: 'forget',
                      child: Text(context.l.ofisRemoveFromRecent),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the three ways in: a coloured square, or a white one.
class _Door extends StatelessWidget {
  const _Door({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.fill,
  });

  final IconData icon;
  final String title, detail;
  final VoidCallback onTap;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = fill == null ? scheme.onSurface : Colors.white;
    return Material(
      color: fill ?? scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: fill == null
            ? BorderSide(color: scheme.outlineVariant)
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          height: 96,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, color: fill == null ? OfisColors.navy : ink),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink.withValues(alpha: .8),
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.strong = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(
        onPressed: onTap,
        avatar: Icon(icon, size: 16, color: OfisColors.navy),
        label: Text(label),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: strong ? OfisColors.navy : scheme.onSurface,
        ),
        backgroundColor: strong
            ? OfisColors.navy.withValues(alpha: .1)
            : scheme.surface,
        side: BorderSide(
          color: strong ? Colors.transparent : scheme.outlineVariant,
        ),
        shape: const StadiumBorder(),
      ),
    );
  }
}

class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: OfisColors.orange.withValues(alpha: .1),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: OfisColors.orange.withValues(alpha: .3)),
    ),
    child: InkWell(
      key: const ValueKey('ofis-phone-live'),
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: OfisColors.orange,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.group_outlined, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l.ofisLive,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    context.l.ofisLiveDetail,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What a new document is begun as (docs/design/ofis-mobil-taslak.png, 6).
enum OfisNewChoice { word, udf, text, fromPictures }

/// The sheet "Yeni" opens: a blank Word, UDF or text document, or a PDF
/// made of pictures and PDFs.
Future<OfisNewChoice?> showOfisNewSheet(
  BuildContext context,
) => showModalBottomSheet<OfisNewChoice>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (sheet) {
    Widget option(
      OfisNewChoice choice,
      Widget badge,
      String title,
      String detail,
    ) => ListTile(
      key: ValueKey('ofis-new-${choice.name}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: badge,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(detail),
      onTap: () => Navigator.pop(sheet, choice),
    );
    final muted = Theme.of(sheet).colorScheme.onSurfaceVariant;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sheet.l.ofisNewSheetTitle,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              sheet.l.ofisNewSheetDetail,
              style: TextStyle(fontSize: 12, color: muted),
            ),
            const SizedBox(height: 8),
            option(
              OfisNewChoice.word,
              const OfisBadge(label: 'DOCX', color: OfisColors.word),
              sheet.l.ofisNewWord,
              sheet.l.ofisNewWordDetail,
            ),
            option(
              OfisNewChoice.udf,
              const OfisBadge(label: 'UDF', color: OfisColors.navy),
              sheet.l.ofisNewUdf,
              sheet.l.ofisNewUdfDetail,
            ),
            option(
              OfisNewChoice.text,
              const OfisBadge(label: 'TXT', color: OfisColors.muted),
              sheet.l.ofisNewText,
              sheet.l.ofisNewTextDetail,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
              child: Text(
                sheet.l.ofisNewOther,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .8,
                  color: muted,
                ),
              ),
            ),
            option(
              OfisNewChoice.fromPictures,
              Container(
                width: 38,
                height: 44,
                decoration: BoxDecoration(
                  color: OfisColors.orange.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.photo_library_outlined,
                  color: OfisColors.orange,
                ),
              ),
              sheet.l.ofisImagesToPdf,
              sheet.l.ofisImagesToPdfDetail,
            ),
          ],
        ),
      ),
    );
  },
);

/// Ofis's tools (docs/design/ofis-mobil-taslak.png, 5), by group; the ones
/// not made yet are shown, marked "Yakında" (docs/ofis-mobil-envanter.md).
enum OfisTool {
  merge(Icons.call_merge_rounded),
  split(Icons.vertical_split_outlined),
  pages(Icons.grid_view_rounded),
  rotate(Icons.rotate_right_rounded),
  pageNumbers(Icons.tag_rounded),
  compress(Icons.compress_rounded),
  sign(Icons.draw_outlined),
  watermark(Icons.approval_outlined),
  encrypt(Icons.lock_outline_rounded),
  annotate(Icons.edit_note_rounded),
  form(Icons.fact_check_outlined),
  ocr(Icons.document_scanner_outlined),
  toPdf(Icons.picture_as_pdf_outlined),
  toWord(Icons.description_outlined),
  toImage(Icons.image_outlined);

  const OfisTool(this.icon);
  final IconData icon;

  String label(BuildContext context) => switch (this) {
    merge => context.l.ofisToolMerge,
    split => context.l.ofisToolSplit,
    pages => context.l.ofisToolPages,
    rotate => context.l.ofisToolRotate,
    pageNumbers => context.l.ofisToolPageNumbers,
    compress => context.l.ofisToolCompress,
    sign => context.l.ofisToolSign,
    watermark => context.l.ofisToolWatermark,
    encrypt => context.l.ofisToolEncrypt,
    annotate => context.l.ofisToolAnnotate,
    form => context.l.ofisToolForm,
    ocr => context.l.ofisToolOcr,
    toPdf => context.l.ofisToolToPdf,
    toWord => context.l.ofisToolToWord,
    toImage => context.l.ofisToolToImage,
  };

  /// The orange group's, the rest the navy's.
  bool get security => this == sign || this == watermark || this == encrypt;
}

/// The tools, on a page of their own: for the document shown ([path]), or,
/// from the first page, one chosen when the tool needs it.
class OfisToolsPage extends StatelessWidget {
  const OfisToolsPage({
    super.key,
    required this.ready,
    required this.onTool,
    this.path,
  });

  final String? path;

  /// The tools made; the others say "Yakında".
  final Set<OfisTool> ready;
  final ValueChanged<OfisTool> onTool;

  static const groups = [
    [
      OfisTool.merge,
      OfisTool.split,
      OfisTool.pages,
      OfisTool.rotate,
      OfisTool.pageNumbers,
      OfisTool.compress,
    ],
    [OfisTool.sign, OfisTool.watermark, OfisTool.encrypt],
    [OfisTool.annotate, OfisTool.form, OfisTool.ocr],
    [OfisTool.toPdf, OfisTool.toWord, OfisTool.toImage],
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final headings = [
      context.l.ofisToolsPages,
      context.l.ofisToolsSecurity,
      context.l.ofisToolsContent,
      context.l.ofisToolsConvert,
    ];
    final path = this.path;
    return Scaffold(
      key: const ValueKey('ofis-tools'),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l.ofisTools,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              path == null ? context.l.ofisToolsNoDocument : p.basename(path),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              for (var g = 0; g < groups.length; g++) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                  child: Text(
                    headings[g],
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .8,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.25,
                  children: [
                    for (final tool in groups[g]) _tile(context, tool),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, OfisTool tool) {
    final scheme = Theme.of(context).colorScheme;
    final made = ready.contains(tool);
    final color = tool.security ? OfisColors.orange : OfisColors.navy;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        key: ValueKey('ofis-tool-${tool.name}'),
        borderRadius: BorderRadius.circular(13),
        onTap: made
            ? () => onTool(tool)
            : () => showNotice(
                context,
                context.l.ofisToolSoon,
                detail: context.l.ofisToolSoonDetail,
              ),
        child: Opacity(
          opacity: made ? 1 : .55,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(tool.icon, size: 20, color: color),
              ),
              const SizedBox(height: 6),
              Text(
                tool.label(context),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (!made)
                Text(
                  context.l.ofisToolSoon,
                  style: TextStyle(
                    fontSize: 9.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The row under a document shown on a phone (docs/design/
/// ofis-mobil-taslak.png, 2): share, the tools, print, and Düzenle where
/// the document can be written in.
class OfisPreviewActions extends StatelessWidget {
  const OfisPreviewActions({
    super.key,
    required this.onShare,
    required this.onTools,
    required this.onPrint,
    this.onEdit,
  });

  final VoidCallback onShare, onTools, onPrint;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget action(Key key, IconData icon, String label, VoidCallback onTap) =>
        Expanded(
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22, color: scheme.onSurfaceVariant),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    return Material(
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
          child: Row(
            children: [
              action(
                const ValueKey('ofis-preview-share'),
                Icons.share_outlined,
                context.l.ofisShare,
                onShare,
              ),
              action(
                const ValueKey('ofis-preview-tools'),
                Icons.handyman_outlined,
                context.l.ofisTools,
                onTools,
              ),
              action(
                const ValueKey('ofis-preview-print'),
                Icons.print_outlined,
                context.l.ofisPrint,
                onPrint,
              ),
              if (onEdit case final edit?)
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: FilledButton.icon(
                      key: const ValueKey('ofis-edit'),
                      style: FilledButton.styleFrom(
                        backgroundColor: OfisColors.navy,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: edit,
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      label: Text(context.l.ofisEdit),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ofis's settings on a phone, from below: how it looks, its language,
/// and what it is.
///
/// [defaultApp]: Ofis made the app documents open in. Android only: an
/// iPhone lets no app be the one documents open in.
Future<void> showOfisSettings(
  BuildContext context,
  ThemeController appearance, {
  bool? defaultApp,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (sheet) => SafeArea(
    child: ListenableBuilder(
      listenable: appearance,
      builder: (sheet, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sheet.l.ofisSettings,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            Text(
              sheet.l.ofisAppearance,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SegmentedButton<ThemeMode>(
              key: const ValueKey('ofis-settings-theme'),
              segments: [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text(sheet.l.ofisAppearanceSystem),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text(sheet.l.ofisAppearanceLight),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text(sheet.l.ofisAppearanceDark),
                ),
              ],
              selected: {appearance.mode},
              onSelectionChanged: (chosen) => appearance.setMode(chosen.first),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    sheet.l.languageMenu,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const LanguageButton(),
              ],
            ),
            const Divider(height: 28),
            if (defaultApp ?? Platform.isAndroid)
              ListTile(
                key: const ValueKey('ofis-settings-default-app'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.open_in_browser_rounded),
                title: Text(sheet.l.ofisDefaultApp),
                subtitle: Text(sheet.l.ofisDefaultAppDetail),
                onTap: () {
                  Navigator.pop(sheet);
                  unawaited(
                    showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const DefaultViewerDialog(),
                    ),
                  );
                },
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.info_outline_rounded),
              title: Text(sheet.l.ofisAbout),
              onTap: () {
                Navigator.pop(sheet);
                showFolioAbout(context);
              },
            ),
          ],
        ),
      ),
    ),
  ),
);
