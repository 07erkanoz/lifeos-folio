import '../../services/ai/ai_assistant.dart' show AiAssistant;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../services/search/library_controller.dart';
import '../theme/theme_controller.dart';

class LibrarySidebar extends StatelessWidget {
  final LibraryController library;
  final ThemeController appearance;
  final bool compact;
  final String group;
  final VoidCallback pickFiles;
  final VoidCallback pickFolder;
  final VoidCallback openSettings;
  final VoidCallback showStatus;
  final ValueChanged<String> selectGroup;

  /// A folder sent to the office or this person's devices ([office]), or
  /// shared out of Folio; null where it is not offered.
  final void Function(String path, {required bool office})? shareFolder;
  final ValueChanged<int> selectFolder;

  /// The UYAP cases kept on this computer, listed under UYAP when it is
  /// chosen: each case's key, number, court and how many documents came new
  /// at its last fetch.
  final List<(String, String, String, int)> uyapCases;

  /// The portfolio's open cases, as Dava Dosyalarım counts them; null
  /// until it is read, and then [uyapCases], the cases kept in detail.
  final int? uyapCount;

  /// Where UYAP's documents are saved: the archive folder that stands as
  /// UYAP in the list of folders, not as one more folder.
  final String? uyapFolder;

  /// Whether UYAP can be reached from this Folio at all: on a phone only
  /// the cases already kept are shown.
  final bool uyapAvailable;

  /// The desktop's first page, at the top of the list.
  final bool showHome;

  /// The cases with something new in them: new to the portfolio, or with
  /// documents not yet looked at.
  final int uyapFresh;

  /// The agenda's hearings today, for the badge beside Ajanda.
  final int agendaToday;

  /// UETS notifications not yet opened, for the badge beside UETS.
  final int uetsUnread;

  /// UYAP's notifications not yet read, for the badge beside them.
  final int uyapNotices;

  /// The office's unread messages and the open tasks given to this user.
  final int messagesUnread, tasksOpen;

  /// Whether an office is founded; without one there are no tasks or
  /// messages to go to.
  final bool office;

  /// Gelenler's unopened count; null while nothing has come.
  final int? inbox;

  /// Opens the folded panel on this page, or folds it; null where the
  /// window's width decides alone.
  final VoidCallback? onTogglePanel;

  /// Whether the panel is open on the page, not only looked into while
  /// folded: what its button does follows it.
  final bool panelOpen;

  /// Whether the panel names Folio at its top: not where the window's bar
  /// does already.
  final bool showBrand;

  /// The panel's widths, open and folded to its icons.
  static const openWidth = 236.0, foldedWidth = 76.0;

  const LibrarySidebar({
    super.key,
    required this.library,
    required this.appearance,
    required this.compact,
    required this.group,
    required this.pickFiles,
    required this.pickFolder,
    required this.openSettings,
    required this.showStatus,
    required this.selectGroup,
    this.shareFolder,
    required this.selectFolder,
    this.uyapCases = const [],
    this.uyapCount,
    this.uyapFolder,
    this.uyapAvailable = false,
    this.showHome = false,
    this.uyapFresh = 0,
    this.agendaToday = 0,
    this.uetsUnread = 0,
    this.uyapNotices = 0,
    this.messagesUnread = 0,
    this.office = false,
    this.cash = true,
    this.inbox,
    this.tasksOpen = 0,
    this.onTogglePanel,
    this.panelOpen = true,
    this.showBrand = true,
  });

  /// Whether the Kasa is shown: alone always; in an office to those who
  /// see the money.
  final bool cash;

  bool get _showUyap => uyapAvailable || uyapCases.isNotEmpty;

  bool _isUyapFolder(String path) =>
      uyapFolder != null && p.equals(path, uyapFolder!);

  /// A folder's own menu: sent or shared whole, its subfolders with it.
  Future<void> _folderMenu(BuildContext context, String path) async {
    final share = shareFolder;
    if (share == null) return;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.send_outlined),
              title: const Text('Klasörü gönder (büro / cihazlarım)'),
              onTap: () => Navigator.pop(context, 'buro'),
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('Klasörü paylaş'),
              onTap: () => Navigator.pop(context, 'paylas'),
            ),
          ],
        ),
      ),
    );
    if (v != null) share(path, office: v == 'buro');
  }

  @override
  Widget build(BuildContext context) => _content(context);

  Widget _content(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: Container(
        width: compact ? foldedWidth : openWidth,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: scheme.outlineVariant)),
        ),
        // The whole list scrolls in a low window; in a tall one the index
        // and Ayarlar stay at the bottom.
        child: CustomScrollView(
          slivers: [
            SliverList.list(
              children: [
                if (showBrand)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      compact ? 0 : 20,
                      18,
                      compact ? 0 : 16,
                      16,
                    ),
                    child: _brand(context),
                  )
                else
                  const SizedBox(height: 14),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 16),
                  child: compact
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            IconButton.filled(
                              tooltip: 'Dosya Aç',
                              onPressed: pickFiles,
                              color: scheme.onPrimary,
                              icon: const Icon(Icons.add_rounded),
                            ),
                            const SizedBox(height: 8),
                            IconButton.outlined(
                              tooltip: 'Klasör Ekle',
                              onPressed: pickFolder,
                              icon: const Icon(
                                Icons.create_new_folder_outlined,
                              ),
                            ),
                          ],
                        )
                      // The two ways in side by side: a file, the button;
                      // a folder, the square beside it.
                      : Row(
                          children: [
                            Expanded(
                              child: _labelOrIcon(
                                context,
                                'Dosya Aç',
                                // The panel less its margins and the
                                // folder button beside it.
                                room: openWidth - 32 - 8 - 42,
                                padding: 40,
                                full: FilledButton.icon(
                                  key: const ValueKey('sidebar-open-file'),
                                  onPressed: pickFiles,
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: const Text('Dosya Aç'),
                                ),
                                icon: IconButton.filled(
                                  key: const ValueKey('sidebar-open-file'),
                                  tooltip: 'Dosya Aç',
                                  onPressed: pickFiles,
                                  color: scheme.onPrimary,
                                  icon: const Icon(Icons.add_rounded),
                                ),
                                stretch: true,
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.outlined(
                              tooltip: 'Klasör Ekle',
                              onPressed: pickFolder,
                              style: IconButton.styleFrom(
                                side: BorderSide(color: scheme.outlineVariant),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                fixedSize: const Size(42, 42),
                              ),
                              icon: const Icon(
                                Icons.create_new_folder_outlined,
                                size: 19,
                              ),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 18),
                if (showHome)
                  _nav(
                    context,
                    Icons.home_outlined,
                    'Anasayfa',
                    'home',
                    null,
                    key: const ValueKey('nav-home'),
                  ),
                _nav(
                  context,
                  Icons.grid_view_rounded,
                  'Tüm Evraklar',
                  'all',
                  library.total,
                ),
                _nav(
                  context,
                  Icons.description_outlined,
                  'Belgeler',
                  'documents',
                  null,
                ),
                _nav(
                  context,
                  Icons.photo_library_outlined,
                  'Galeri',
                  'images',
                  null,
                ),
                // İçtihat araması buradan kaldırıldı: bu liste arşivin
                // görünümlerini sayar, o ise dışarıdaki bir bankaya sorulan
                // ayrı bir soru. Yazarken sorulur, editörün araç çubuğundan.
                // The office: the cases, the agenda and the notifications, one
                // under another (UYGULAMAPLANI §10).
                if (!compact) _heading(context, 'BÜRO'),
                if (_showUyap)
                  _nav(
                    context,
                    Icons.gavel_rounded,
                    'Dava Dosyalarım',
                    'uyap',
                    uyapCount ?? uyapCases.length,
                    key: const ValueKey('uyap-folder'),
                    selected: group == 'uyap' || group.startsWith('uyap:'),
                    badge: uyapFresh > 0
                        ? _badge(context, '$uyapFresh yeni', danger: false)
                        : null,
                  ),
                if (_showUyap)
                  _nav(
                    context,
                    Icons.notifications_outlined,
                    'UYAP Bildirimleri',
                    'bildirim',
                    null,
                    key: const ValueKey('uyap-notices'),
                    badge: uyapNotices > 0
                        ? _badge(context, '$uyapNotices', danger: false)
                        : null,
                  ),
                _nav(
                  context,
                  Icons.event_note_rounded,
                  'Ajanda',
                  'agenda',
                  null,
                  key: const ValueKey('agenda'),
                  badge: agendaToday > 0
                      ? _badge(context, 'Bugün $agendaToday', danger: false)
                      : null,
                ),
                _nav(
                  context,
                  Icons.mark_email_unread_outlined,
                  'Tebligatlarım',
                  'uets',
                  null,
                  key: const ValueKey('uets'),
                  badge: uetsUnread > 0
                      ? _badge(context, '$uetsUnread', danger: true)
                      : null,
                ),
                _nav(
                  context,
                  Icons.lan_outlined,
                  'Büro ağı',
                  'buro',
                  null,
                  key: const ValueKey('office-network-nav'),
                ),
                _nav(
                  context,
                  Icons.sync_rounded,
                  'Senkron',
                  'senkron',
                  null,
                  key: const ValueKey('sync-nav'),
                ),
                if (inbox case final n?)
                  _nav(
                    context,
                    Icons.inbox_outlined,
                    'Gelenler',
                    'gelenler',
                    null,
                    key: const ValueKey('inbox-nav'),
                    badge: n > 0 ? _badge(context, '$n', danger: true) : null,
                  ),
                _nav(
                  context,
                  Icons.people_alt_outlined,
                  'Müvekkiller',
                  'muvekkiller',
                  null,
                  key: const ValueKey('clients-nav'),
                ),
                if (cash)
                  _nav(
                    context,
                    Icons.account_balance_wallet_outlined,
                    'Kasa',
                    'kasa',
                    null,
                    key: const ValueKey('cash-nav'),
                  ),
                // Not there at all while the AI features are off.
                if (AiAssistant.shown)
                  _nav(
                    context,
                    Icons.auto_awesome_outlined,
                    'Yapay zekâ',
                    'yapayzeka',
                    null,
                    key: const ValueKey('ai-nav'),
                  ),
                if (office) ...[
                  _nav(
                    context,
                    Icons.task_alt_rounded,
                    'Görevler',
                    'gorevler',
                    null,
                    key: const ValueKey('tasks-nav'),
                    badge: tasksOpen > 0
                        ? _badge(context, '$tasksOpen', danger: false)
                        : null,
                  ),
                  _nav(
                    context,
                    Icons.forum_outlined,
                    'Mesajlar',
                    'mesajlar',
                    null,
                    key: const ValueKey('messages-nav'),
                    badge: messagesUnread > 0
                        ? _badge(context, '$messagesUnread', danger: true)
                        : null,
                  ),
                ],
                const SizedBox(height: 14),
                if (!compact)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: Row(
                      children: [
                        Text(
                          'KLASÖRLER',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Klasör Ekle',
                          onPressed: pickFolder,
                          icon: const Icon(Icons.add, size: 16),
                          constraints: const BoxConstraints(
                            minWidth: 24,
                            minHeight: 24,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!compact)
                  ListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    children: [
                      for (final source in library.sources.where(
                        (s) => s.folder && !_isUyapFolder(s.path),
                      ))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Tooltip(
                            message: source.path,
                            child: ListTile(
                              dense: true,
                              minTileHeight: 42,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              selected: library.sourceId == source.id,
                              selectedTileColor: scheme.primary.withValues(
                                alpha: .08,
                              ),
                              leading: Icon(
                                source.error == null
                                    ? Icons.folder_outlined
                                    : Icons.folder_off_outlined,
                                size: 18,
                                color: source.error == null
                                    ? scheme.onSurfaceVariant
                                    : scheme.error,
                              ),
                              minLeadingWidth: 18,
                              title: Text(
                                source.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${source.count}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (shareFolder != null)
                                    IconButton(
                                      key: ValueKey(
                                        'folder-share-${source.id}',
                                      ),
                                      tooltip: 'Klasörü gönder ya da paylaş',
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 28,
                                        minHeight: 28,
                                      ),
                                      icon: const Icon(
                                        Icons.ios_share_rounded,
                                        size: 16,
                                      ),
                                      onPressed: () =>
                                          _folderMenu(context, source.path),
                                    ),
                                ],
                              ),
                              onTap: () => selectFolder(source.id),
                              onLongPress: shareFolder == null
                                  ? null
                                  : () => _folderMenu(context, source.path),
                            ),
                          ),
                        ),
                      if (library.sources.where((s) => s.folder).isEmpty &&
                          !_showUyap)
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(
                            'Klasörleriniz tek yerde.\nEkleyin, içeriklerinde arayın.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.6,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.all(compact ? 12 : 16),
                  child: Column(
                    children: [
                      if (!compact)
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: showStatus,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  library.active
                                      ? Icons.sync
                                      : Icons.offline_bolt_outlined,
                                  color: scheme.primary,
                                  size: 20,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        library.active
                                            ? 'İndeksleniyor'
                                            : 'Yerel arşiv',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      ListenableBuilder(
                                        listenable: library.progress,
                                        builder: (context, _) => Text(
                                          library.active
                                              ? '${library.processed} / ${library.toProcess}'
                                              : '${library.searchable} içerik aranabilir',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  size: 16,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (onTogglePanel != null)
                        IconButton(
                          key: const ValueKey('sidebar-toggle'),
                          tooltip: panelOpen
                              ? 'Paneli bu sayfada daralt'
                              : compact
                              ? 'Paneli bu sayfada açık tut'
                              : 'Açık tut (üstünden çekilince daralmasın)',
                          onPressed: onTogglePanel,
                          icon: Icon(
                            panelOpen
                                ? Icons.keyboard_double_arrow_left_rounded
                                : compact
                                ? Icons.keyboard_double_arrow_right_rounded
                                : Icons.push_pin_outlined,
                            size: 18,
                          ),
                        ),
                      if (compact)
                        IconButton(
                          tooltip: 'İndeks durumu',
                          onPressed: showStatus,
                          icon: const Icon(Icons.storage_outlined),
                        ),
                      if (compact) ...[
                        IconButton(
                          key: const ValueKey('sidebar-settings'),
                          tooltip: 'Ayarlar',
                          onPressed: openSettings,
                          icon: const Icon(Icons.settings_outlined, size: 18),
                        ),
                        const SizedBox(height: 12),
                        _themeTrack(
                          context,
                          _themeButton(
                            context,
                            appearance.mode == ThemeMode.dark
                                ? ThemeMode.light
                                : ThemeMode.dark,
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            // On a phone or tablet the word fell under the
                            // icon beside the theme switch: the icon alone,
                            // named by its tooltip.
                            if (_touchOs)
                              IconButton(
                                key: const ValueKey('sidebar-settings'),
                                tooltip: 'Ayarlar',
                                onPressed: openSettings,
                                icon: Icon(
                                  Icons.settings_outlined,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            Expanded(
                              child: _touchOs
                                  ? const SizedBox.shrink()
                                  : _labelOrIcon(
                                      context,
                                      'Ayarlar',
                                      // The panel less its margins and the
                                      // theme switch beside it.
                                      room: openWidth - 32 - 102,
                                      padding: 24,
                                      full: TextButton.icon(
                                        key: const ValueKey('sidebar-settings'),
                                        onPressed: openSettings,
                                        style: TextButton.styleFrom(
                                          foregroundColor: scheme.onSurface,
                                          alignment: Alignment.centerLeft,
                                        ),
                                        icon: Icon(
                                          Icons.settings_outlined,
                                          size: 18,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                        label: const Text('Ayarlar'),
                                      ),
                                      icon: IconButton(
                                        key: const ValueKey('sidebar-settings'),
                                        tooltip: 'Ayarlar',
                                        onPressed: openSettings,
                                        icon: Icon(
                                          Icons.settings_outlined,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                            ),
                            SizedBox(
                              width: 102,
                              child: _themeTrack(
                                context,
                                Row(
                                  children: [
                                    for (final mode in ThemeMode.values)
                                      Expanded(
                                        child: _themeButton(context, mode),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A button with its word where the word fits on one line, else its icon
  /// alone, named by its tooltip: with large type the word broke in two
  /// ("Ayar-lar") or the button grew a second line ("Dosya / Aç").
  static Widget _labelOrIcon(
    BuildContext context,
    String label, {
    required double room,
    required double padding,
    required Widget full,
    required Widget icon,
    bool stretch = false,
  }) {
    // Measured, not laid out: the panel's list asks its children's
    // heights, which a LayoutBuilder cannot answer; its width is fixed.
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(context).style
            .merge(Theme.of(context).textTheme.labelLarge),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // The icon, the gap after it and the button's own [padding].
    final needed = painter.width + 18 + 8 + padding;
    painter.dispose();
    if (needed <= room) return full;
    return stretch ? icon : Align(alignment: Alignment.centerLeft, child: icon);
  }

  /// Android and iOS, where the settings button is its icon alone.
  static bool get _touchOs =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// The app's mark and name at the top of the panel; the mark alone when
  /// it is folded.
  Widget _brand(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Drawn, not a picture: the panel opens with the window, and a
    // picture to decode at start is one thing more before it shows.
    final mark = Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary,
            Color.lerp(scheme.primary, Colors.black, .25)!,
          ],
        ),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(
        Icons.auto_stories_rounded,
        size: 18,
        color: scheme.onPrimary,
      ),
    );
    if (compact) return Center(child: mark);
    return Row(
      children: [
        mark,
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'LifeOS '),
                TextSpan(
                  text: 'Folio',
                  style: TextStyle(color: scheme.primary),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -.3,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  Widget _themeTrack(BuildContext context, Widget child) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
    ),
    child: child,
  );

  Widget _themeButton(BuildContext context, ThemeMode mode) {
    final scheme = Theme.of(context).colorScheme;
    final selected = appearance.mode == mode;
    return Tooltip(
      message: switch (mode) {
        ThemeMode.system => 'Sistem teması',
        ThemeMode.light => 'Beyaz tema',
        ThemeMode.dark => 'Siyah tema',
      },
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () => appearance.setMode(mode),
        child: Container(
          height: 28,
          decoration: BoxDecoration(
            color: selected ? scheme.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: selected
                ? const [
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 3,
                      offset: Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Icon(
            switch (mode) {
              ThemeMode.system => Icons.brightness_auto_outlined,
              ThemeMode.light => Icons.light_mode_outlined,
              ThemeMode.dark => Icons.dark_mode_outlined,
            },
            size: 15,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 16, 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  /// The pill beside Ajanda and UETS: the accent for today's hearings, red
  /// for unread notifications.
  Widget _badge(BuildContext context, String text, {required bool danger}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: danger
              ? const Color(0xFFD93B3B)
              : Theme.of(context).colorScheme.primary,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      );

  Widget _nav(
    BuildContext context,
    IconData icon,
    String title,
    String value,
    int? count, {
    Key? key,
    bool? selected,
    Widget? badge,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = selected ?? (group == value && library.sourceId == null);
    return Padding(
      key: key,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 1),
      child: Tooltip(
        message: compact ? title : '',
        child: Material(
          color: isSelected ? scheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => selectGroup(value),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 0 : 12,
                vertical: compact ? 11 : 9,
              ),
              child: Row(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: isSelected
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isSelected ? scheme.primary : scheme.onSurface,
                        ),
                      ),
                    ),
                    ?badge,
                    if (count != null && badge == null)
                      Text(
                        '$count',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: isSelected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
