import 'dart:async';
import 'dart:convert';

import '../platform/system_notices.dart';
import '../security/app_lock.dart';
import '../uyap/case_news.dart';
import '../uyap/uyap_case_store.dart';
import 'observed.dart' show caseKey;
import 'portal_database.dart';
import 'uyap_notice.dart';

/// Which new UYAP notifications pop up on the desktop: all kinds at
/// first; the lawyer may turn it off, or leave out kinds.
class UyapNoticeAlerts {
  final bool on;
  final Set<UyapNoticeKind> quiet;

  /// Whether a phone looks for them with Folio closed, too.
  final bool background;

  /// Whether a notification says what came (the case, the hearing, the
  /// deadline) or only that something did. Folio locked with its password
  /// says only that, whatever this is.
  final bool details;

  /// Whether documents that came new to a case are told, too.
  final bool documents;

  const UyapNoticeAlerts({
    this.on = true,
    this.quiet = const {},
    this.background = true,
    this.details = true,
    this.documents = true,
  });

  UyapNoticeAlerts copyWith({
    bool? on,
    Set<UyapNoticeKind>? quiet,
    bool? background,
    bool? details,
    bool? documents,
  }) => UyapNoticeAlerts(
    on: on ?? this.on,
    quiet: quiet ?? this.quiet,
    background: background ?? this.background,
    details: details ?? this.details,
    documents: documents ?? this.documents,
  );

  bool tells(UyapNotice n) => on && !quiet.contains(n.kind);

  static const _key = 'uyap_notice_alerts';

  static UyapNoticeAlerts of(PortalDatabase db) {
    try {
      final json = jsonDecode(db.meta(_key) ?? '{}');
      if (json is! Map) return const UyapNoticeAlerts();
      return UyapNoticeAlerts(
        on: json['acik'] != false,
        background: json['arkaplan'] != false,
        details: json['ayrinti'] != false,
        documents: json['evrak'] != false,
        quiet: {
          for (final name in (json['sessiz'] as List?) ?? const [])
            for (final k in UyapNoticeKind.values)
              if (k.name == name) k,
        },
      );
    } catch (_) {
      return const UyapNoticeAlerts();
    }
  }

  void save(PortalDatabase db) => db.setMeta(
    _key,
    jsonEncode({
      'acik': on,
      'arkaplan': background,
      'ayrinti': details,
      'evrak': documents,
      'sessiz': [for (final k in quiet) k.name],
    }),
  );
}

/// Whether a notification may say only that something came: the lawyer
/// asked so, or Folio is locked with its password (in the background, where
/// Folio is not open, whenever a password is set).
bool noticesHidden(PortalDatabase db) {
  if (!UyapNoticeAlerts.of(db).details) return true;
  return AppLock.instance.locked;
}

/// [notices] told on the computer's or phone's own notifications, as the
/// lawyer chose: each with its case, or one word for many at once.
/// [ask]: whether leave may be asked for here (not from the background).
Future<void> tellUyapNotices(
  PortalDatabase db,
  List<UyapNotice> notices, {
  bool ask = true,
}) async {
  final alerts = UyapNoticeAlerts.of(db);
  final told = [
    for (final n in notices)
      if (alerts.tells(n)) n,
  ];
  if (told.isEmpty) return;
  if (noticesHidden(db)) {
    await SystemNotices.instance.show(
      id: 1,
      title: 'LifeOS Folio',
      body: told.length == 1
          ? 'Yeni bir UYAP bildirimi var'
          : '${told.length} yeni UYAP bildirimi var',
      payload: 'notices:',
      ask: ask,
    );
    return;
  }
  final cases = db.cases();
  String line(UyapNotice n) => switch (cases[n.caseKey]) {
    null => n.body.length > 140 ? '${n.body.substring(0, 140)}…' : n.body,
    final c => '${c.number} · ${c.court}',
  };
  if (told.length > 3) {
    await SystemNotices.instance.show(
      id: 1,
      title: '${told.length} yeni UYAP bildirimi',
      body: told.take(4).map((n) => n.title).join(', '),
      payload: 'notices:',
      ask: ask,
    );
    return;
  }
  for (final n in told) {
    await SystemNotices.instance.show(
      // Its own, not its title's: another of the same title in the same
      // minute would put this one out.
      id:
          '${n.rows.first.source.name}:${n.rows.first.id}'.hashCode &
          0x7fffffff,
      title: n.title.isEmpty ? 'UYAP bildirimi' : n.title,
      body: line(n),
      payload: 'notice:${n.signature}',
      ask: ask,
    );
  }
}

/// The word of documents that came new to cases: one for all that came in
/// one go, as a sync finds them case after case over some minutes.
class CaseNewsTeller {
  CaseNewsTeller(
    this._database, {
    this.quiet = const Duration(seconds: 20),
    this.most = const Duration(minutes: 2),
    this.notices,
  });

  /// The computer's or phone's own when null.
  final SystemNotices? notices;

  final Future<PortalDatabase> Function() _database;

  /// Told when nothing more came for this long, [most] after the first
  /// at the latest.
  final Duration quiet, most;

  StreamSubscription<CaseNews>? _heard;
  final _waiting = <CaseNews>[];
  Timer? _soon;
  DateTime? _first;

  void start() => _heard ??= UyapCaseStore.news.listen((news) {
    _waiting.add(news);
    final now = DateTime.now();
    final first = _first ??= now;
    final left = most - now.difference(first);
    _soon?.cancel();
    _soon = Timer(
      left < quiet ? (left.isNegative ? Duration.zero : left) : quiet,
      () => unawaited(tell()),
    );
  });

  /// What waits, told now.
  Future<void> tell() async {
    _soon?.cancel();
    _first = null;
    final news = [..._waiting];
    _waiting.clear();
    if (news.isEmpty) return;
    try {
      await tellCaseNews(await _database(), news, notices: notices);
    } catch (_) {}
  }

  void dispose() {
    unawaited(_heard?.cancel());
    _heard = null;
    _soon?.cancel();
  }
}

/// Documents that came new, told on the computer's or phone's own
/// notifications: a case by its number and what came, or one word for many.
Future<void> tellCaseNews(
  PortalDatabase db,
  List<CaseNews> news, {
  SystemNotices? notices,
}) async {
  final alerts = UyapNoticeAlerts.of(db);
  if (!alerts.on || !alerts.documents) return;
  // A case that came twice meanwhile: its documents together.
  final cases = <String, (CaseNews, Set<String>)>{};
  var count = 0;
  for (final n in news) {
    final names = (cases[caseKey(n.number, n.court)] ??= (n, <String>{})).$2;
    for (final d in n.documents) {
      count++;
      names.add(d.type.isEmpty ? d.title : d.type);
    }
  }
  if (count == 0) return;
  String few(Iterable<String> names) => names.length > 3
      ? '${names.take(3).join(', ')} ve ${names.length - 3} tür daha'
      : names.join(', ');
  final String title, body;
  if (noticesHidden(db)) {
    title = 'LifeOS Folio';
    body = 'Dosyalarınıza yeni evrak geldi';
  } else if (cases.length == 1) {
    final (n, names) = cases.values.single;
    title = '${n.number} dosyasına ${count == 1 ? '' : '$count '}yeni evrak';
    body = '${few(names)} · ${n.court}';
  } else {
    title = '${cases.length} dosyaya $count yeni evrak';
    body = [
      for (final (n, names) in cases.values.take(4))
        '${n.number}: ${few(names)}',
      if (cases.length > 4) 've ${cases.length - 4} dosya daha',
    ].join('\n');
  }
  await (notices ?? SystemNotices.instance).show(
    // Its own each time: the word before it, not read yet, stays.
    id: Object.hash('evrak', DateTime.now()) & 0x7fffffff,
    title: title,
    body: body,
    payload: 'evrak:${cases.length == 1 ? cases.keys.single : ''}',
  );
}
