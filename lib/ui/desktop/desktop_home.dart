import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../models/evrak_file.dart';
import '../../services/office/office_network.dart';
import '../../services/portal/briefing.dart';
import '../../services/portal/portal_channel.dart';
import '../../services/portal/portal_sync.dart';
import '../../services/sync/own_remote.dart';
import '../../services/uets/uets_api.dart';
import '../../services/uyap/uyap_case_links.dart';
import '../../services/uyap/uyap_mobile_api.dart';
import '../../services/uyap/uyap_web_service.dart';
import '../agenda/agenda_page.dart' show AgendaColors;
import '../agenda/mobile_connect.dart';
import '../agenda/uets_connect.dart';
import '../help/help_button.dart';
import '../search/global_search.dart';
import '../search/home_search_box.dart';
import '../widgets/uyap_connect_view.dart';
import '../theme/folio_palette.dart';
import '../live/live_hub.dart';
import 'briefing_board.dart';

/// What the desktop's first page shows of the office, gathered by the home
/// page from the portal database.
class DesktopHomeOffice {
  const DesktopHomeOffice({
    this.briefing = const Briefing(),
    this.loaded = true,
    this.unread = 0,
  });

  final Briefing briefing;

  /// False until it was gathered once: nothing is said to be empty before.
  final bool loaded;

  /// The UETS notices unread.
  final int unread;
}

/// What the "Cihazlarım" card says of the person's other devices.
class HomeDevices {
  const HomeDevices({required this.status, this.ok = false, this.none = false});

  final String status;

  /// All kept alike lately; no other device yet.
  final bool ok, none;

  /// As [net] and the relay know them at [now].
  static HomeDevices of(OfficeNetwork net, OwnRemote relay, DateTime now) {
    final own = net.ownKnown;
    if (own.isEmpty) {
      return const HomeDevices(
        status: 'Telefonunuzu ya da öteki bilgisayarınızı ekleyin',
        none: true,
      );
    }
    DateTime? last(String id) {
      final a = net.synced[id], b = relay.metAt[id];
      return a == null || (b != null && b.isAfter(a)) ? b : a;
    }

    final online = own.where((d) => net.isOnline(d.deviceId)).length;
    final times = [for (final d in own) ?last(d.deviceId)]..sort();
    String clock(DateTime t) =>
        '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';
    final count = own.length == 1
        ? (online == 1 ? '${own.single.name} ağda' : own.single.name)
        : '${own.length} cihaz${online > 0 ? ', $online ağda' : ''}';
    final at = times.lastOrNull;
    return HomeDevices(
      status: at == null
          ? '$count. Bu açılışta henüz eşitlenmedi'
          : '$count. Son eşitleme ${clock(at)}',
      ok: times.length == own.length || online > 0,
    );
  }
}

/// The desktop's first page, a briefing (docs/design/brifing-taslak.html):
/// the day in one sentence, the portals and the person's devices, what came
/// new from UYAP beside the days ahead, the chosen one read next to them,
/// and the documents worked on last.
class DesktopHome extends StatefulWidget {
  const DesktopHome({
    super.key,
    required this.name,
    required this.recent,
    required this.office,
    required this.onSearch,
    required this.onOpen,
    required this.onEdit,
    required this.onSendUyap,
    required this.onArchive,
    required this.onDrafts,
    required this.onAgenda,
    required this.onUets,
    this.onNewDocument,
    this.onOpenToEdit,
    this.onScan,
    this.onJoinLive,
    this.onShareLive,
    this.onShareLiveFile,
    this.briefing,
    this.onDevices,
    this.devices,
    this.onRefresh,
    this.search,
    this.onFound,
    this.onShowCases,
    this.links,
    this.now,
  });

  /// "Av. Deniz Yılmaz"; empty for none.
  final String name;
  final List<EvrakFile> recent;
  final DesktopHomeOffice office;

  /// The archive searched for these words: Enter with nothing found, or
  /// its group's "tümünü göster".
  final ValueChanged<String> onSearch;

  /// What is found as it is typed, grouped (UYAP's cases, parties and
  /// documents, the archive, the agenda); null for the archive alone.
  final GlobalSearch? search;

  /// Opens the one place of a row found.
  final ValueChanged<Found>? onFound;

  /// Dava Dosyalarım searched for these words.
  final ValueChanged<String>? onShowCases;
  final ValueChanged<EvrakFile> onOpen, onEdit, onSendUyap;
  final VoidCallback onArchive, onDrafts, onAgenda, onUets;

  /// The header's Editör (20 Ekim 2026, approved mockup): a new document,
  /// and one chosen on the computer, each in this window's editor, where
  /// live sharing, the UYAP panel and the network are.
  final VoidCallback? onNewDocument, onOpenToEdit;

  /// Camera to PDF; null where there is no scanner.
  final VoidCallback? onScan;

  /// A document shared live from another office joined by its code; one
  /// chosen to share live (Canlı belge, approved mockup 26 Ekim 2026).
  final VoidCallback? onJoinLive, onShareLive;

  /// [EvrakFile] shared live: opened in the editor, its code made.
  final ValueChanged<EvrakFile>? onShareLiveFile;

  /// What the briefing's buttons do; null shows it alone.
  final BriefingHandlers? briefing;

  /// Senkron, from "Cihazlarım"; null hides the card. What it says of them
  /// is asked of the network, unless [devices] is given.
  final VoidCallback? onDevices;
  final HomeDevices? devices;

  /// The briefing made again: as the hours pass, what is said of the day's
  /// hearings changes.
  final VoidCallback? onRefresh;

  final UyapCaseLinks? links;
  final DateTime Function()? now;

  @override
  State<DesktopHome> createState() => _DesktopHomeState();
}

class _DesktopHomeState extends State<DesktopHome> {
  /// The search field's, for Ctrl K.
  final _searchFocus = FocusNode();

  /// The briefing's item read beside the lists, and those put aside here
  /// until the page is given a briefing without them.
  String? _chosen;
  final _aside = <String>{};
  final _board = FocusNode(debugLabel: 'briefing');

  /// The briefing as it stands, without what was just put aside.
  Briefing get _briefing => widget.office.briefing.without(_aside);

  /// [items] put aside at once; the one after them is read next.
  void _putAside(List<BriefingItem> items) {
    final all = [for (final i in _briefing.items) i.id];
    final gone = {for (final i in items) i.id};
    final at = all.indexWhere(gone.contains);
    final next =
        all.skip(at < 0 ? 0 : at).where((i) => !gone.contains(i)).firstOrNull ??
        all.where((i) => !gone.contains(i)).lastOrNull;
    setState(() {
      _aside.addAll([for (final i in items) i.token]);
      _chosen = next;
    });
  }

  Timer? _tick;
  int _ticks = 0;

  /// The case each document is written for, as far as it is known.
  final _cases = <String, UyapCaseLink?>{};

  DateTime _now() => (widget.now ?? DateTime.now)();
  UyapCaseLinks get _links => widget.links ?? UyapCaseLinks.instance;

  static const _months = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', //
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
  ];
  static const _days = [
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
    'Pazar',
  ];

  @override
  void initState() {
    super.initState();
    _statsFor = widget.recent.map((f) => f.path).join('\n');
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {});
      unawaited(_restat());
      if (++_ticks % 10 == 0) widget.onRefresh?.call();
    });
    _loadCases();
  }

  @override
  void didUpdateWidget(DesktopHome old) {
    super.didUpdateWidget(old);
    // A document saved or opened: the list is looked at afresh. The list is
    // the same one changed in place, so its paths are compared.
    final paths = widget.recent.map((f) => f.path).join('\n');
    if (paths != _statsFor) {
      _statsFor = paths;
      _stats.clear();
    }
    _loadCases();
    final now = {for (final i in widget.office.briefing.items) i.token};
    _aside.removeWhere((t) => !now.contains(t));
  }

  @override
  void dispose() {
    _board.dispose();
    _tick?.cancel();
    _searchFocus.dispose();
    super.dispose();
  }

  void _loadCases() {
    for (final f in widget.recent.take(12)) {
      if (_cases.containsKey(f.path)) continue;
      _cases[f.path] = null;
      unawaited(
        _links.of(f.path).then((link) {
          if (mounted && link != null) setState(() => _cases[f.path] = link);
        }, onError: (Object _) {}),
      );
    }
  }

  String _greeting(DateTime t) => t.hour >= 5 && t.hour < 12
      ? 'Günaydın'
      : t.hour >= 12 && t.hour < 18
      ? 'İyi günler'
      : 'İyi akşamlar';

  static String _two(int v) => v.toString().padLeft(2, '0');
  static String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  /// "Bugün 08:47", "Dün 16:02", "5 Ekim".
  String _when(DateTime t) {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    if (day == today) return 'Bugün ${_clock(t)}';
    if (day == today.subtract(const Duration(days: 1))) {
      return 'Dün ${_clock(t)}';
    }
    return t.year == now.year
        ? '${t.day} ${_months[t.month - 1]}'
        : '${t.day} ${_months[t.month - 1]} ${t.year}';
  }

  /// "bugün 08:47", "dün 17:20", "3 gün önce".
  String _ago(DateTime t) {
    final now = _now();
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(t.year, t.month, t.day)).inDays;
    if (days <= 0) return 'bugün ${_clock(t)}';
    if (days == 1) return 'dün ${_clock(t)}';
    if (days < 30) return '$days gün önce';
    return _when(t);
  }

  DateTime? _modified(EvrakFile f) => _statOf(f.path).$2;

  /// Whether each recent file is there, and when it last changed: looked at
  /// once, then again each half minute off the window's thread. Asked of
  /// the disk three times a build, a document on a network or OneDrive
  /// folder held every frame.
  final _stats = <String, (bool, DateTime?)>{};
  String? _statsFor;

  (bool, DateTime?) _statOf(String path) => _stats[path] ??= _statNow(path);

  static (bool, DateTime?) _statNow(String path) {
    try {
      return _seen(File(path).statSync());
    } catch (_) {
      return (false, null);
    }
  }

  static (bool, DateTime?) _seen(FileStat s) =>
      s.type == FileSystemEntityType.file || s.type == FileSystemEntityType.link
      ? (true, s.modified)
      : (false, null);

  /// The paths taken first: the list is changed in place while the disk is
  /// asked. One at a time; what one finds after the list was looked at
  /// afresh ([_statsFor] changed) is dropped.
  Future<void> _restat() async {
    if (_restating) return;
    _restating = true;
    try {
      final paths = [for (final f in widget.recent) f.path];
      final asked = _statsFor;
      final found = <String, (bool, DateTime?)>{};
      for (final path in paths) {
        try {
          found[path] = _seen(await File(path).stat());
        } catch (_) {
          found[path] = (false, null);
        }
      }
      if (!mounted || asked != _statsFor) return;
      var changed = false;
      found.forEach((path, now) {
        if (_stats[path] != now) changed = true;
        _stats[path] = now;
      });
      if (changed) setState(() {});
    } finally {
      _restating = false;
    }
  }

  bool _restating = false;

  static String _kind(EvrakFile f) {
    final ext = p.extension(f.path).replaceFirst('.', '').toUpperCase();
    return ext.isEmpty || ext.length > 4 ? f.format.label : ext;
  }

  Widget _card({Key? key, required Widget child, EdgeInsets? padding}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: key,
      padding: padding ?? const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _searchFocus.requestFocus(),
      },
      child: ColoredBox(
        color: dark ? Theme.of(context).colorScheme.surface : AgendaColors.page,
        child: LayoutBuilder(
          builder: (context, box) {
            // By the reader's text size: large type leaves four cards no
            // room beside each other.
            final type = MediaQuery.textScalerOf(context).scale(14) / 14;
            final wide = box.maxWidth / math.max(1.0, type) >= 1000;
            // Room for the large words and the portals' cards; elsewhere (a
            // Fold, a tablet, a low window) all is set close, so that the
            // page is seen whole. By the window's height, which a keyboard
            // does not change.
            final roomy = wide && MediaQuery.sizeOf(context).height >= 860;
            final gap = roomy ? 16.0 : 10.0;
            // The lists take what the page leaves them; it scrolls only
            // where they would be left too little. Always this one tree:
            // the search keeps its words as the keyboard comes and goes.
            return SingleChildScrollView(
              child: SizedBox(
                height: math.max(
                  box.maxHeight,
                  (roomy ? 780 : 560) * math.max(1.0, type),
                ),
                child: Padding(
                  padding: roomy
                      ? const EdgeInsets.fromLTRB(28, 18, 28, 20)
                      : const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _head(context),
                      SizedBox(height: gap),
                      _saying(context, roomy: roomy),
                      SizedBox(height: gap),
                      _portals(
                        context,
                        slim: !roomy,
                        across: roomy || box.maxWidth / type >= 660,
                      ),
                      SizedBox(height: gap),
                      Expanded(child: _boardCard(context)),
                      SizedBox(height: gap),
                      _documents(context, slim: !roomy),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _boardCard(BuildContext context) {
    final h = widget.briefing;
    return BriefingBoard(
      briefing: _briefing,
      loaded: widget.office.loaded,
      selected: _chosen,
      focusNode: _board,
      onSelect: (id) => setState(() => _chosen = id),
      onAgenda: widget.onAgenda,
      handlers: BriefingHandlers(
        onAction: (item, action) {
          h?.onAction(item, action);
          // Decided on: it goes to the agenda, or off the page.
          if (action.what == BriefingDo.notOurs) _putAside([item]);
        },
        onLine: (item, line) => h?.onLine(item, line),
        onRead: (items) {
          h?.onRead(items);
          _putAside(items);
        },
        onDone: (item) {
          h?.onDone(item);
          _putAside([item]);
        },
      ),
    );
  }

  /// The day in one sentence, and when UYAP was read.
  Widget _saying(BuildContext context, {required bool roomy}) {
    final now = _now();
    final b = widget.office.briefing;
    final line = [
      widget.name.isEmpty
          ? _greeting(now)
          : '${_greeting(now)}, ${widget.name}',
      '${now.day} ${_months[now.month - 1]} ${_days[now.weekday - 1]}',
      briefingReadLine(b, now),
    ].where((s) => s.isNotEmpty).join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.office.loaded)
          SizedBox(height: roomy ? 30 : 23)
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: BriefingSentence(
              pieces: b.sentence,
              size: roomy ? 22 : 17,
              onItem: (id) {
                setState(() => _chosen = id);
                _board.requestFocus();
              },
            ),
          ),
        SizedBox(height: roomy ? 5 : 2),
        Text(
          line,
          key: const ValueKey('home-line'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: AgendaColors.muted),
        ),
      ],
    );
  }

  Widget _head(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: HomeSearchBox(
                focusNode: _searchFocus,
                search: widget.search,
                onSearch: widget.onSearch,
                onFound: widget.onFound,
                onShowCases: widget.onShowCases,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        if (widget.onJoinLive != null || widget.onShareLive != null) ...[
          const SizedBox(width: 10),
          _liveButton(context),
        ],
        if (widget.onNewDocument != null) ...[
          const SizedBox(width: 10),
          _editorButton(context),
        ],
        const SizedBox(width: 4),
        const HelpButton(Help.home),
      ],
    );
  }

  /// Canlı belge: a document shared live from another office joined by
  /// its code, or one of these shared.
  Widget _liveButton(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MenuAnchor(
      menuChildren: [
        if (widget.onJoinLive case final join?)
          MenuItemButton(
            key: const ValueKey('home-live-join'),
            leadingIcon: const Icon(Icons.login_rounded, size: 18),
            onPressed: join,
            child: const Text('Davet koduyla katıl…'),
          ),
        if (widget.onShareLive case final share?)
          MenuItemButton(
            key: const ValueKey('home-live-share'),
            leadingIcon: const Icon(Icons.cast_rounded, size: 18),
            onPressed: share,
            child: const Text('Bir belgeyi paylaş…'),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        key: const ValueKey('home-live'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          side: BorderSide(color: scheme.primary, width: 1.3),
        ),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.cast_connected_rounded, size: 18),
        label: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Canlı belge'),
            Icon(Icons.expand_more_rounded, size: 18),
          ],
        ),
      ),
    );
  }

  /// Editör: the document left off in this window's editor, or a new one
  /// when there is none; its arrow lists the rest.
  Widget _editorButton(BuildContext context) {
    final editable = [
      for (final f in widget.recent)
        if (f.format.canEdit) f,
    ];
    final last = editable.firstOrNull;
    void openDefault() =>
        last == null ? widget.onNewDocument!() : widget.onEdit(last);
    MenuItemButton item(
      Key key,
      IconData icon,
      String label,
      VoidCallback? onPressed, {
      String? detail,
    }) => MenuItemButton(
      key: key,
      leadingIcon: Icon(icon, size: 18),
      onPressed: onPressed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: detail == null
            ? Text(label)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AgendaColors.muted),
                  ),
                ],
              ),
      ),
    );
    final scheme = Theme.of(context).colorScheme;
    const left = BorderRadius.horizontal(left: Radius.circular(10));
    const right = BorderRadius.horizontal(right: Radius.circular(10));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: last == null
              ? 'Yeni belge'
              : 'Kaldığım yerden: ${last.name}',
          child: FilledButton.icon(
            key: const ValueKey('home-editor'),
            style: FilledButton.styleFrom(
              shape: const RoundedRectangleBorder(borderRadius: left),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: openDefault,
            icon: const Icon(Icons.edit_note_rounded, size: 19),
            label: const Text('Editör'),
          ),
        ),
        const SizedBox(width: 1),
        MenuAnchor(
          menuChildren: [
            if (last != null)
              item(
                const ValueKey('home-editor-last'),
                Icons.play_arrow_rounded,
                'Kaldığım yerden',
                () => widget.onEdit(last),
                detail: last.name,
              ),
            item(
              const ValueKey('home-editor-new'),
              Icons.note_add_outlined,
              'Yeni belge…',
              widget.onNewDocument,
            ),
            item(
              const ValueKey('home-editor-open'),
              Icons.folder_open_outlined,
              Platform.isAndroid || Platform.isIOS
                  ? 'Cihazdan aç…'
                  : 'Bilgisayardan aç…',
              widget.onOpenToEdit,
            ),
            if (widget.onScan case final scan?)
              item(
                const ValueKey('home-editor-scan'),
                Icons.document_scanner_outlined,
                'Kameradan PDF tara…',
                scan,
              ),
            if (editable.length > 1) ...[
              const Divider(height: 8),
              for (final f in editable.skip(1).take(5))
                item(
                  ValueKey('home-editor-recent-${f.path}'),
                  Icons.description_outlined,
                  f.name,
                  () => widget.onEdit(f),
                ),
            ],
          ],
          builder: (context, controller, _) => FilledButton(
            key: const ValueKey('home-editor-menu'),
            style: FilledButton.styleFrom(
              shape: const RoundedRectangleBorder(borderRadius: right),
              padding: EdgeInsets.zero,
              minimumSize: const Size(34, 40),
              backgroundColor: scheme.primary,
            ),
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
          ),
        ),
      ],
    );
  }

  // The portals.

  static String _left(DateTime until) {
    final d = until.difference(DateTime.now());
    if (d.isNegative) return 'süresi doldu';
    if (d.inDays > 0) return '${d.inDays} gün ${d.inHours % 24} sa';
    if (d.inHours > 0) return '${d.inHours} sa ${d.inMinutes % 60} dk';
    return '${d.inMinutes} dk';
  }

  /// The portals and the devices: cards, or [slim] ones; four [across], or
  /// two and two.
  Widget _portals(
    BuildContext context, {
    required bool slim,
    required bool across,
  }) {
    final web = UyapWebService.instance;
    final mobile = UyapMobileApi.instance;
    final uets = UetsApi.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ?PortalSync.started,
        web.session,
        mobile.session,
        uets.session,
      ]),
      builder: (context, _) {
        final sync = PortalSync.started;
        ChannelSync state(PortalChannel c) =>
            sync?.state(c) ?? const ChannelSync();
        String last(PortalChannel c) {
          final at = state(c).finished;
          return at == null ? '' : ', ${_clock(at)} alındı';
        }

        String under(PortalChannel c) {
          final progress = state(c).progress;
          return progress == null ? 'Alınıyor…' : 'Alınıyor, $progress';
        }

        final webSession = web.session.value;
        final mobileSession = mobile.session.value;
        final uetsSession = uets.session.value;
        final uetsSoon =
            uetsSession != null &&
            uetsSession.expires.difference(DateTime.now()).inMinutes < 10;
        final mobileState = state(PortalChannel.uyapMobile);
        Widget lay(List<Widget> cards) {
          final rows = across
              ? [cards]
              : [cards.take(2).toList(), cards.skip(2).toList()];
          return Column(
            children: [
              for (final (n, row) in rows.indexed) ...[
                if (n > 0) SizedBox(height: slim ? 6 : 10),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, w) in row.indexed) ...[
                        if (i > 0) SizedBox(width: slim ? 8 : 10),
                        Expanded(child: w),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        }

        return lay([
          _portal(
            slim: slim,
            key: const ValueKey('home-portal-web'),
            icon: Icons.account_balance_outlined,
            fill: AgendaColors.hearingFill,
            tint: AgendaColors.hearing,
            title: 'UYAP Web',
            dot: web.connected
                ? AgendaColors.ok
                : tone(const Color(0xFF9AA2B1)),
            hint: webSession?.user,
            status: !web.connected
                ? 'Bağlı değil'
                : state(PortalChannel.uyapWeb).running
                ? under(PortalChannel.uyapWeb)
                : webSession == null
                ? 'Bağlı'
                : '${_left(DateTime.now().add(webSession.remaining()))} kaldı'
                      '${last(PortalChannel.uyapWeb)}',
            busy: state(PortalChannel.uyapWeb).running,
            connected: web.connected,
            action: web.connected ? 'Yenile' : 'Bağlan',
            onAction: () => web.connected
                ? unawaited(
                    PortalSync.instance.syncByHand(PortalChannel.uyapWeb),
                  )
                : unawaited(connectUyapWeb(context)),
          ),
          _portal(
            slim: slim,
            key: const ValueKey('home-portal-mobile'),
            icon: Icons.gavel_rounded,
            fill: AgendaColors.eHearingFill,
            tint: AgendaColors.eHearing,
            title: 'UYAP Mobil',
            dot: mobile.connected
                ? AgendaColors.ok
                : tone(const Color(0xFF9AA2B1)),
            optional: true,
            status: !mobile.connected
                ? 'Bağlı değil, isteğe bağlı'
                : mobileState.running
                ? under(PortalChannel.uyapMobile)
                : '${_left(mobileSession?.expires ?? DateTime.now())} geçerli'
                      '${last(PortalChannel.uyapMobile)}',
            busy: mobileState.running,
            connected: mobile.connected,
            action: mobile.connected ? 'Yenile' : 'Bağlan',
            onAction: () async {
              PortalSync.begin();
              if (mobile.connected) {
                unawaited(
                  PortalSync.instance.syncByHand(PortalChannel.uyapMobile),
                );
              } else {
                await connectUyapMobile(context, api: mobile);
              }
            },
          ),
          _portal(
            slim: slim,
            key: const ValueKey('home-portal-uets'),
            icon: Icons.mark_email_unread_outlined,
            fill: AgendaColors.deadlineFill,
            tint: AgendaColors.deadline,
            title: 'UETS',
            dot: !uets.connected
                ? tone(const Color(0xFF9AA2B1))
                : uetsSoon
                ? AgendaColors.task
                : AgendaColors.ok,
            onTap: widget.onUets,
            status: [
              if (state(PortalChannel.uets).running)
                under(PortalChannel.uets)
              else if (uets.connected && uetsSession != null)
                uetsSoon
                    ? '${_left(uetsSession.expires)} sonra kapanacak'
                    : '${_left(uetsSession.expires)} kaldı'
              else
                'Bağlı değil',
              if (widget.office.unread > 0) '${widget.office.unread} okunmamış',
            ].join(', '),
            busy: state(PortalChannel.uets).running,
            connected: uets.connected,
            action: uets.connected ? 'Yenile' : 'Bağlan',
            onAction: () {
              PortalSync.begin();
              final sync = PortalSync.instance;
              if (uets.connected) {
                unawaited(sync.syncUets());
              } else {
                unawaited(
                  connectUets(context, api: uets, secrets: sync.secrets),
                );
              }
            },
          ),
          if (widget.onDevices != null) _devicesCard(context, slim: slim),
        ]);
      },
    );
  }

  /// The person's other devices, and whether they are kept alike.
  Widget _devicesCard(BuildContext context, {required bool slim}) {
    Widget card(HomeDevices d) => _portal(
      slim: slim,
      key: const ValueKey('home-devices'),
      icon: Icons.devices_rounded,
      fill: AgendaColors.taskFill,
      tint: AgendaColors.task,
      title: 'Cihazlarım',
      dot: d.ok ? AgendaColors.ok : tone(const Color(0xFF9AA2B1)),
      status: d.status,
      busy: false,
      connected: true,
      icons: false,
      action: d.none ? 'Cihaz ekle' : 'Ayrıntı',
      onAction: widget.onDevices!,
    );
    final given = widget.devices;
    if (given != null) return card(given);
    final net = OfficeNetwork.instance, relay = OwnRemote.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([net, relay]),
      builder: (_, _) => card(HomeDevices.of(net, relay, _now())),
    );
  }

  Widget _portal({
    required ValueKey<String> key,
    required IconData icon,
    required Color fill,
    required Color tint,
    required String title,
    required Color dot,
    required String status,
    required bool busy,
    required bool connected,
    required String action,
    required VoidCallback onAction,
    VoidCallback? onTap,
    String? hint,

    /// Not asked for as the others are: its button is the quieter one.
    bool optional = false,
    bool icons = true,
    bool slim = false,
  }) {
    if (slim) {
      return _slimPortal(
        key: key,
        title: title,
        dot: dot,
        status: status,
        busy: busy,
        hint: hint,
        action: action,
        icon: !icons
            ? Icons.chevron_right_rounded
            : connected
            ? Icons.sync_rounded
            : Icons.add_rounded,
        strong: !connected && !optional,
        onAction: onAction,
        onTap: onTap,
      );
    }
    final style = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(
          fontFamily: 'Inter',
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    );
    final words = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Tooltip(
                message: [?hint, status].join('\n'),
                child: Text(
                  status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: AgendaColors.muted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    final button = connected
        ? icons
              ? OutlinedButton.icon(
                  key: ValueKey('${key.value}-action'),
                  onPressed: busy ? null : onAction,
                  style: style,
                  icon: busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 16),
                  label: Text(action),
                )
              : OutlinedButton(
                  key: ValueKey('${key.value}-action'),
                  onPressed: onAction,
                  style: style,
                  child: Text(action),
                )
        : optional
        ? OutlinedButton(
            key: ValueKey('${key.value}-action'),
            onPressed: onAction,
            style: style,
            child: Text(action),
          )
        : FilledButton(
            key: ValueKey('${key.value}-action'),
            onPressed: onAction,
            style: style,
            child: Text(action),
          );
    return _card(
      key: key,
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      child: Row(
        children: [
          if (MediaQuery.sizeOf(context).width >= 1680) ...[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: tint, size: 19),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: onTap == null
                ? words
                : InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: onTap,
                    child: words,
                  ),
          ),
          const SizedBox(width: 8),
          button,
        ],
      ),
    );
  }

  // The document worked on last.

  List<EvrakFile> get _existing => [
    for (final f in widget.recent)
      if (_statOf(f.path).$1) f,
  ];

  /// "Kaldığınız belgeler": the three worked on last, each with what else
  /// can be done of it.
  /// A portal in two short lines, pressed as a whole: the same as its card
  /// where the page is small.
  Widget _slimPortal({
    required ValueKey<String> key,
    required String title,
    required Color dot,
    required String status,
    required bool busy,
    required String? hint,
    required String action,
    required IconData icon,
    required bool strong,
    required VoidCallback onAction,
    required VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: key,
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap ?? (busy ? null : onAction),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 3, 2, 3),
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: [?hint, status].join('\n'),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: dot,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AgendaColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox.square(
                dimension: 40,
                child: IconButton(
                  key: ValueKey('${key.value}-action'),
                  tooltip: action,
                  padding: EdgeInsets.zero,
                  onPressed: busy ? null : onAction,
                  icon: busy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          icon,
                          size: 20,
                          color: strong
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _documents(BuildContext context, {required bool slim}) {
    final files = _existing.take(3).toList();
    Widget link(Key key, String text, VoidCallback onTap) => TextButton(
      key: key,
      onPressed: onTap,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(text),
    );
    const none = 'Açtığınız ve düzenlediğiniz belgeler burada görünür.';
    if (slim) {
      return _card(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
        child: Row(
          children: [
            if (files.isEmpty)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    none,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: AgendaColors.muted),
                  ),
                ),
              ),
            for (final (n, f) in files.indexed)
              Expanded(child: _document(context, n, f, slim: true)),
            PopupMenuButton<VoidCallback>(
              key: const ValueKey('home-documents-menu'),
              tooltip: 'Taslaklar ve tüm evraklar',
              icon: Icon(
                Icons.folder_open_outlined,
                size: 20,
                color: AgendaColors.muted,
              ),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: widget.onArchive,
                  child: const Text('Tüm evraklar'),
                ),
                PopupMenuItem(
                  value: widget.onDrafts,
                  child: const Text('Taslaklar'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return _card(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Kaldığınız belgeler',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              link(const ValueKey('home-drafts'), 'Taslaklar', widget.onDrafts),
              link(
                const ValueKey('home-archive'),
                'Tüm evraklar',
                widget.onArchive,
              ),
            ],
          ),
          if (files.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
              child: Text(
                none,
                style: TextStyle(fontSize: 13, color: AgendaColors.muted),
              ),
            )
          else
            Row(
              children: [
                for (final (n, f) in files.indexed)
                  Expanded(child: _document(context, n, f)),
                for (var n = files.length; n < 3; n++) const Spacer(),
              ],
            ),
        ],
      ),
    );
  }

  Widget _document(
    BuildContext context,
    int n,
    EvrakFile f, {
    bool slim = false,
  }) {
    final link = _cases[f.path];
    final modified = _modified(f);
    final edits = f.format.canEdit;
    return InkWell(
      key: ValueKey('home-recent-$n'),
      borderRadius: BorderRadius.circular(9),
      // A PDF is most often read, not written: its pencil is in the menu.
      onTap: () => edits && f.format != EvrakFormat.pdf
          ? widget.onEdit(f)
          : widget.onOpen(f),
      child: Padding(
        padding: slim
            ? const EdgeInsets.only(left: 8)
            : const EdgeInsets.fromLTRB(10, 6, 2, 6),
        child: Row(
          children: [
            SizedBox(
              width: slim ? 34 : 42,
              child: Text(
                _kind(f),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AgendaColors.muted,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.basenameWithoutExtension(f.path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    [
                      ?link?.number,
                      if (modified != null) _ago(modified),
                    ].join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AgendaColors.muted),
                  ),
                ],
              ),
            ),
            PopupMenuButton<VoidCallback>(
              key: ValueKey('home-recent-menu-$n'),
              tooltip: 'Belge seçenekleri',
              icon: Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: AgendaColors.muted,
              ),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => widget.onOpen(f),
                  child: const Text('Önizle'),
                ),
                if (edits)
                  PopupMenuItem(
                    value: () => widget.onEdit(f),
                    child: const Text('Düzenle'),
                  ),
                if (f.format == EvrakFormat.udf)
                  PopupMenuItem(
                    key: const ValueKey('home-recent-send'),
                    value: () => widget.onSendUyap(f),
                    child: const Text('UYAP’a gönder'),
                  ),
                if (widget.onShareLiveFile case final share?
                    when LiveHub.shareable(f.format))
                  PopupMenuItem(
                    value: () => share(f),
                    child: const Text('Canlı paylaş'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
