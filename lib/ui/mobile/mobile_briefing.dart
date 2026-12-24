import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/office/office_network.dart';
import '../../services/portal/briefing.dart';
import '../../services/sync/own_remote.dart';
import '../agenda/agenda_page.dart' show AgendaColors;
import '../desktop/briefing_board.dart';
import '../desktop/desktop_home.dart' show DesktopHomeOffice, HomeDevices;

/// The briefing on a phone's first page: the day in one sentence, the
/// portals and the person's devices, what came new and the days ahead. The
/// one tapped is read in a sheet.
class MobileBriefing extends StatefulWidget {
  const MobileBriefing({
    super.key,
    required this.office,
    required this.handlers,
    this.channels,
    this.onAgenda,
    this.onDevices,
    this.devices,
    this.onRefresh,
    this.now,
  });

  final DesktopHomeOffice office;
  final BriefingHandlers handlers;

  /// The portals' state.
  final Widget? channels;
  final VoidCallback? onAgenda;

  /// Senkron; null hides the devices' line. What it says is asked of the
  /// network, unless [devices] is given.
  final VoidCallback? onDevices;
  final HomeDevices? devices;

  /// The briefing made again, as the hours pass.
  final VoidCallback? onRefresh;
  final DateTime Function()? now;

  @override
  State<MobileBriefing> createState() => _MobileBriefingState();
}

class _MobileBriefingState extends State<MobileBriefing>
    with AutomaticKeepAliveClientMixin {
  /// Put aside here until the page is given a briefing without them.
  final _aside = <String>{};
  Timer? _tick;

  @override
  bool get wantKeepAlive => true;

  DateTime _now() => (widget.now ?? DateTime.now)();
  Briefing get _briefing => widget.office.briefing.without(_aside);

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(
      const Duration(minutes: 5),
      (_) => widget.onRefresh?.call(),
    );
  }

  @override
  void didUpdateWidget(MobileBriefing old) {
    super.didUpdateWidget(old);
    final now = {for (final i in widget.office.briefing.items) i.token};
    _aside.removeWhere((t) => !now.contains(t));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _putAside(List<BriefingItem> items) {
    if (!mounted) return;
    setState(() => _aside.addAll([for (final i in items) i.token]));
  }

  /// What the page does ([asked]), and what is done with leaves the lists.
  /// Not asked of the widget as it is pressed: a phone unfolded while the
  /// sheet is open takes this briefing off the page, the sheet stays.
  BriefingHandlers _handlersOf(BriefingHandlers asked) => BriefingHandlers(
    onAction: (item, action) {
      asked.onAction(item, action);
      if (action.what == BriefingDo.notOurs) _putAside([item]);
    },
    onLine: asked.onLine,
    onRead: (items) {
      asked.onRead(items);
      _putAside(items);
    },
    onDone: (item) {
      asked.onDone(item);
      _putAside([item]);
    },
  );

  /// The one tapped, read in a sheet that goes before what is asked in it.
  void _open(String id) {
    final item = _briefing.items.where((i) => i.id == id).firstOrNull;
    if (item == null) return;
    final handlers = _handlersOf(widget.handlers);
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheet) {
          void close() => Navigator.of(sheet).pop();
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * .85,
            ),
            child: SafeArea(
              top: false,
              child: BriefingDetail(
                item: item,
                sheet: true,
                handlers: BriefingHandlers(
                  onAction: (item, action) {
                    close();
                    handlers.onAction(item, action);
                  },
                  onLine: (item, line) {
                    close();
                    handlers.onLine(item, line);
                  },
                  onRead: (items) {
                    close();
                    handlers.onRead(items);
                  },
                  onDone: (item) {
                    close();
                    handlers.onDone(item);
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final office = widget.office;
    final read = briefingReadLine(office.briefing, _now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (office.loaded)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BriefingSentence(
                  pieces: office.briefing.sentence,
                  onItem: _open,
                  size: 18,
                ),
                if (read.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    read,
                    style: TextStyle(fontSize: 12.5, color: AgendaColors.muted),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 14),
        if (widget.channels case final channels?) ...[
          channels,
          const SizedBox(height: 8),
        ],
        if (widget.onDevices != null) ...[
          _devices(context),
          const SizedBox(height: 12),
        ],
        BriefingBoard(
          briefing: _briefing,
          loaded: office.loaded,
          phone: true,
          selected: null,
          onSelect: _open,
          onAgenda: widget.onAgenda,
          handlers: _handlersOf(widget.handlers),
        ),
      ],
    );
  }

  /// Whether the person's other devices are kept alike, in one line.
  Widget _devices(BuildContext context) {
    final given = widget.devices;
    if (given != null) return _devicesLine(context, given);
    final net = OfficeNetwork.instance, relay = OwnRemote.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([net, relay]),
      builder: (context, _) =>
          _devicesLine(context, HomeDevices.of(net, relay, _now())),
    );
  }

  Widget _devicesLine(BuildContext context, HomeDevices d) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        key: const ValueKey('mobile-devices'),
        borderRadius: BorderRadius.circular(12),
        onTap: widget.onDevices,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Icon(
                d.none ? Icons.devices_rounded : Icons.sync_rounded,
                size: 18,
                color: d.ok ? AgendaColors.ok : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  d.status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
