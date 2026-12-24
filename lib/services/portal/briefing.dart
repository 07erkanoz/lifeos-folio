import 'dart:convert';

import '../editor/suggestions/phrases.dart' show foldPhrase;
import '../legal/deadlines/aidiyet.dart' show vekilOlarakGeciyor;
import '../uyap/case_news.dart';
import '../uyap/uyap_case_data.dart';
import '../uyap/uyap_case_store.dart';
import 'case_record_facts.dart';
import 'observed.dart';
import 'portal_database.dart';
import 'portal_deadline.dart';
import 'portal_hearing.dart';
import 'portal_sync.dart' show isClosedStatus;
import 'uyap_notice.dart';

/// How a row's time is coloured: a day like others, one coming close, one
/// that is due.
enum BriefingTone { plain, soon, urgent }

/// What a button of an item does; done by the page that shows it.
enum BriefingDo {
  openCase,
  openDocument,
  askAi,
  openHearing,
  openDay,
  openNotice,
  openUyapNotices,
  messageClient,
  confirmDeadline,
  notOurs,
  addDeadline,
  openTasks,
}

class BriefingAction {
  const BriefingAction(this.what, this.label, {this.target});
  final BriefingDo what;
  final String label;

  /// The document's key, the notice's id, the deadline's; the day of the
  /// agenda to open, when it is not the item's.
  final String? target;
}

/// A line under an item: a document, or a case, opened from it.
class BriefingLine {
  const BriefingLine(
    this.text, {
    this.detail = '',
    this.caseKey,
    this.document,
  });
  final String text, detail;
  final String? caseKey, document;
}

/// One thing of the day: a row of the list, and what is said of it beside.
class BriefingItem {
  const BriefingItem({
    required this.id,
    required this.when,
    required this.title,
    required this.line,
    this.tone = BriefingTone.plain,
    this.place = '',
    this.heading = '',
    this.text = '',
    this.source = '',
    this.linesTitle = '',
    this.lines = const [],
    this.actions = const [],
    this.caseKey,
    this.day,
    this.hearing,
    this.agenda,
    this.notices = const [],
    this.read = const {},
    this.dismiss = const [],
  });

  final String id;

  /// "10:30", "Bugün", "22 Ara".
  final String when;
  final BriefingTone tone;
  final String title, line;

  /// Beside the list: where it is and for whom, then a paragraph under
  /// [heading], where it is known from, and [lines] under [linesTitle].
  final String place, heading, text, source, linesTitle;
  final List<BriefingLine> lines;
  final List<BriefingAction> actions;

  final String? caseKey;
  final DateTime? day;
  final String? hearing;

  /// The agenda's own row, done from here.
  final AgendaItem? agenda;

  /// UYAP's notifications in it, and the keys of the case's new documents
  /// it lists: what "Okundu say" marks, and nothing that
  /// came since.
  final List<UyapNotice> notices;
  final Set<String> read;

  /// The keys kept once it is put aside ([setBriefingDone]).
  final List<String> dismiss;

  /// What it tells of, to know it from one of the same [id] with more in it.
  String get token => [
    id,
    ...read.toList()..sort(),
    for (final n in notices) n.key,
    ...dismiss,
  ].join('\n');

  bool get canRead =>
      read.isNotEmpty || notices.isNotEmpty || dismiss.isNotEmpty;
  bool get canFinish => agenda != null;
}

class BriefingGroup {
  const BriefingGroup(
    this.title,
    this.items, {
    this.empty = '',
    this.later = false,
  });
  final String title, empty;

  /// The days after tomorrow: told short where there is little room.
  final bool later;
  final List<BriefingItem> items;
}

/// A piece of the page's one sentence; [item] names what it opens.
class BriefingPiece {
  const BriefingPiece(this.text, {this.item, this.urgent = false});
  final String text;
  final String? item;
  final bool urgent;
}

class Briefing {
  const Briefing({
    this.sentence = const [],
    this.news = const [],
    this.groups = const [],
    this.recent,
    this.routine = 0,
    this.own = 0,
    this.readAt,
    this.stale = false,
  });

  final List<BriefingPiece> sentence;

  /// What came since: documents, UYAP's notifications, UETS, a hearing
  /// moved, cases closed. The weightier first, then the later.
  final List<BriefingItem> news;

  /// How many of [news], the first ones, are of the last week; the rest is
  /// older, never marked read. Null when all are.
  final int? recent;
  final List<BriefingGroup> groups;

  /// New documents not told one by one: the clerk's slips and receipts,
  /// and those the lawyer sent.
  final int routine, own;

  /// When UYAP was last read, and whether that is too long ago for "no
  /// news" to be said.
  final DateTime? readAt;
  final bool stale;

  Iterable<BriefingItem> get items => [
    ...news,
    for (final g in groups) ...g.items,
  ];

  /// It without the items just put aside, by their [BriefingItem.token].
  Briefing without(Set<String> aside) {
    if (aside.isEmpty) return this;
    bool stays(BriefingItem i) => !aside.contains(i.token);
    return Briefing(
      sentence: sentence,
      news: news.where(stays).toList(),
      recent: news.take(recent ?? news.length).where(stays).length,
      groups: [
        for (final g in groups)
          BriefingGroup(
            g.title,
            g.items.where(stays).toList(),
            empty: g.items.isEmpty ? g.empty : 'Hepsi tamam.',
            later: g.later,
          ),
      ],
      routine: routine,
      own: own,
      readAt: readAt,
      stale: stale,
    );
  }
}

const _doneKey = 'brifing_tamam';

/// What the lawyer put aside on the page, by [BriefingItem.dismiss].
Set<String> briefingDone(PortalDatabase db) => _done(db).keys.toSet();

Map<String, String> _done(PortalDatabase db) {
  try {
    final raw = jsonDecode(db.meta(_doneKey) ?? '{}');
    return {
      if (raw is Map)
        for (final e in raw.entries) '${e.key}': '${e.value}',
    };
  } catch (_) {
    return {};
  }
}

/// Marks the agenda's [row] done, and gives what takes that back: a change
/// of the row read anew, since one of [row] is weighed against what it was
/// before it was done, and changes nothing.
void Function() finishAgenda(PortalDatabase db, AgendaItem row) {
  db.saveAgenda(row.copyWith(done: true));
  return () {
    final now = db.agenda().where((i) => i.id == row.id).firstOrNull;
    if (now != null) db.saveAgenda(now.copyWith(done: false));
  };
}

/// Keeps [keys] put aside, or takes them back. Those of half a year ago go.
void setBriefingDone(
  PortalDatabase db,
  Iterable<String> keys, {
  bool done = true,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final from = at.subtract(const Duration(days: 180)).toIso8601String();
  final all = _done(db)..removeWhere((_, v) => v.compareTo(from) < 0);
  for (final k in keys) {
    done ? all[k] = at.toIso8601String() : all.remove(k);
  }
  db.setMeta(_doneKey, jsonEncode(all));
}

const _months = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', //
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];
const _weekdays = [
  'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', //
  'Cumartesi', 'Pazar',
];

DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
int _daysTo(DateTime now, DateTime t) => DateTime.utc(
  t.year,
  t.month,
  t.day,
).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
String _clock(DateTime t) =>
    '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';

/// "24 Aralık", with the year when it is another.
String briefingDay(DateTime t, DateTime now) =>
    '${t.day} ${_months[t.month - 1]}${t.year == now.year ? '' : ' ${t.year}'}';

String _dayAndWeekday(DateTime t, DateTime now) =>
    '${briefingDay(t, now)} ${_weekdays[t.weekday - 1]}';

/// "Bugün", "Yarın", "Dün", "Cuma", "13 Oca".
String _short(DateTime t, DateTime now) => switch (_daysTo(now, t)) {
  0 => 'Bugün',
  1 => 'Yarın',
  -1 => 'Dün',
  > 1 && < 7 => _weekdays[t.weekday - 1],
  _ => '${t.day} ${_months[t.month - 1].substring(0, 3)}',
};

/// "Antalya 3. Asliye Hukuk Mahkemesi" → "Antalya 3. Asliye Hukuk".
String shortCourt(String court) => court.trim().replaceFirst(
  RegExp(r'\s+(Mahkemesi|Dairesi)$', caseSensitive: false),
  '',
);

/// "bir" … "on", then the number.
String _count(int n) =>
    const [
      'hiç', 'bir', 'iki', 'üç', 'dört', 'beş', //
      'altı', 'yedi', 'sekiz', 'dokuz', 'on',
    ].elementAtOrNull(n) ??
    '$n';
String _capital(String s) => s.isEmpty
    ? s
    : '${s[0] == 'i' ? 'İ' : s[0].toUpperCase()}${s.substring(1)}';

/// Whether a document of [type] ends a case at its court.
bool decisionDocument(String type) {
  final t = foldPhrase(type);
  if (t.contains('bildirim') || t.contains('talep')) return false;
  return t.contains('gerekceli karar') ||
      t.contains('karar ilam') ||
      t.contains('hukum ozeti') ||
      t.contains('degerlendirme karari');
}

bool _minutes(String type) => foldPhrase(type).contains('durusma zapt');

int _weight(UyapCaseDocument d) => decisionDocument(d.type)
    ? 0
    : _minutes(d.type)
    ? 1
    : foldPhrase(d.type).contains('rapor')
    ? 2
    : 3;

/// What the home page tells of the office at [now]: read from [db] and the
/// cases' kept [records] alone, nothing asked of a portal, nothing guessed.
/// What a portal did not say is said to be unknown.
///
/// [tasks] are the office's open ones given to the lawyer, with a day.
///
/// [side] names whom the lawyer acts for in a case, "Ayşe Kara (davacı)";
/// [writable] says whose client can be written to.
Briefing buildBriefing(
  PortalDatabase db, {
  required List<UyapCaseRecord> records,
  required DateTime now,
  String lawyer = '',
  String Function(String caseKey)? side,
  bool Function(String caseKey)? writable,
  List<AgendaItem> tasks = const [],
  bool ai = true,
}) => _Builder(
  db,
  {for (final r in records) caseKey(r.number, r.court): r},
  now,
  lawyer,
  side ?? (_) => '',
  writable ?? (_) => false,
  tasks,
  ai,
).build();

class _Builder {
  _Builder(
    this.db,
    this.records,
    this.now,
    this.lawyer,
    this.side,
    this.writable,
    this.tasks,
    this.ai,
  );

  final PortalDatabase db;
  final Map<String, UyapCaseRecord> records;
  final DateTime now;
  final String lawyer;
  final String Function(String) side;
  final bool Function(String) writable;
  final List<AgendaItem> tasks;

  /// Whether the assistant can be asked here.
  final bool ai;

  late final today = _dayOf(now);
  late final cases = db.cases();
  late final done = briefingDone(db);
  late final hearings = db.hearings(
    from: today,
    to: DateTime(today.year, today.month, today.day + 400),
  );
  late final deadlines = db.deadlines();
  late final Map<String, List<PortalHearing>> hearingsOf = () {
    final out = <String, List<PortalHearing>>{};
    for (final h in hearings) {
      (out[h.caseKey] ??= []).add(h);
    }
    return out;
  }();

  DateTime _on(int days) => DateTime(today.year, today.month, today.day + days);
  bool _isDone(List<String> keys) =>
      keys.isNotEmpty && keys.every(done.contains);

  String _case(String? key) {
    if (key == null) return '';
    final kase = cases[key];
    if (kase != null) return '${kase.number}, ${shortCourt(kase.court)}';
    final r = records[key];
    return r == null ? '' : '${r.number}, ${shortCourt(r.court)}';
  }

  String _place(String? key, [String fallback = '']) {
    final line = _case(key);
    final who = key == null ? '' : side(key);
    return [
      line.isEmpty ? fallback : line,
      if (who.isNotEmpty) 'Müvekkil $who',
    ].where((s) => s.isNotEmpty).join('. ');
  }

  String _readLine(UyapCaseRecord? r) {
    if (r == null) return '';
    final at = r.fetchedAt.toLocal();
    return 'UYAP evrak listesinden, ${briefingDay(at, now)} ${_clock(at)} itibarıyla';
  }

  BriefingAction _openCase() =>
      const BriefingAction(BriefingDo.openCase, 'Dosyayı aç');

  late final DateTime? readAt = () {
    DateTime? last;
    for (final k in const [
      'hearings_at:uyapWeb',
      'hearings_at:uyapMobile',
      'portfolio_at',
      'cases_checked_at',
    ]) {
      final at = DateTime.tryParse(db.meta(k) ?? '')?.toLocal();
      if (at != null && (last == null || at.isAfter(last))) last = at;
    }
    return last;
  }();

  Briefing build() {
    final news = _news();
    final groups = _days();
    final stale =
        readAt == null || now.difference(readAt!) > const Duration(hours: 24);
    return Briefing(
      sentence: _sentence(news.take(_recent).toList(), groups, stale),
      news: news,
      recent: _recent,
      groups: groups,
      routine: _routine,
      own: _own,
      readAt: readAt,
      stale: stale,
    );
  }

  // What came.

  int _routine = 0, _own = 0, _recent = 0;

  /// The new decisions told to have no deadline kept, by case and document:
  /// not said once more among the days ahead. One known from before is,
  /// whatever else came to its case.
  final _warned = <(String, String)>{};

  bool _mine(UyapCaseDocument d) =>
      foldPhrase(d.type).contains('avukat portal') ||
      (lawyer.trim().isNotEmpty && vekilOlarakGeciyor(d.sender, lawyer));

  List<BriefingItem> _news() {
    final out = <(int, DateTime, BriefingItem)>[];
    final withDocuments = <String>{};

    for (final e in records.entries) {
      final r = e.value;
      if (r.fresh.isEmpty) continue;
      final came = <UyapCaseDocument>[];
      for (final d in newsOf(r.documents, r.fresh, now)) {
        _mine(d) ? _own++ : came.add(d);
      }
      final from = now.subtract(const Duration(days: 30));
      _routine += r.documents
          .where(
            (d) =>
                r.fresh.contains(d.key) &&
                routineDocument(d.type) &&
                !(d.date?.isBefore(from) ?? false),
          )
          .length;
      if (came.isEmpty) continue;
      came.sort((a, b) {
        final w = _weight(a).compareTo(_weight(b));
        return w != 0
            ? w
            : (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0));
      });
      withDocuments.add(e.key);
      final item = _documents(e.key, r, came);
      out.add((decisionDocument(came.first.type) ? 1 : 2, item.day!, item));
    }

    for (final n in db.notices()) {
      final at = n.message.sent?.toLocal();
      // A box read whole brings years of them, never marked here: those are
      // the UETS page's.
      if (!n.unread || at == null || at.isBefore(_on(-14))) continue;
      final item = _tebligat(n, at);
      out.add((0, at, item));
    }

    for (final g in db.goneHearings()) {
      if (now.difference(g.noted).inDays > 14 || g.at.isBefore(now)) continue;
      final item = _moved(g);
      if (!_isDone(item.dismiss)) out.add((1, g.noted, item));
    }

    final closed = _closed();
    if (closed != null) out.add((3, closed.day!, closed));

    for (final item in _notices(withDocuments)) {
      out.add((2, item.day!, item));
    }

    // The last week's first, the weightier before; then those left unread
    // from before it.
    bool old((int, DateTime, BriefingItem) o) =>
        o.$1 > 0 && _daysTo(now, o.$2) < -7;
    _recent = out.where((o) => !old(o)).length;
    out.sort((a, b) {
      if (old(a) != old(b)) return old(a) ? 1 : -1;
      if (!old(a) && a.$1 != b.$1) return a.$1.compareTo(b.$1);
      final t = b.$2.compareTo(a.$2);
      return t != 0 ? t : a.$3.id.compareTo(b.$3.id);
    });
    return [for (final o in out) o.$3];
  }

  BriefingLine _document(UyapCaseDocument d, String key) => BriefingLine(
    d.title.isEmpty ? 'Evrak' : d.title,
    detail: d.date == null ? '' : briefingDay(d.date!, now),
    caseKey: key,
    document: d.key,
  );

  BriefingItem _documents(
    String key,
    UyapCaseRecord r,
    List<UyapCaseDocument> came,
  ) {
    final first = came.first;
    final newest = came
        .map((d) => d.date)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final day = newest ?? r.fetchedAt.toLocal();
    final decision = came.where((d) => decisionDocument(d.type)).firstOrNull;
    final open = [
      for (final d in came)
        if (decisionDocument(d.type) && !_hasDeadline(key, d.date ?? day)) d,
    ];
    _warned.addAll([for (final d in open) (key, d.key)]);
    final hearing = _nextHearing(key);
    final notes = [
      if (open.isNotEmpty)
        '${came.where((d) => decisionDocument(d.type)).length == 1 ? 'Bu karar' : '${briefingDay(open.first.date ?? day, now)} tarihli karar'} için Folio’da kayıtlı süre yok. Süre, kararın size '
            'tebliğiyle başlar.',
      if (hearing != null && _daysTo(now, hearing.at) <= 21)
        'Bu dosyanın duruşması ${_hearingDay(hearing.at)}.',
    ];
    return BriefingItem(
      id: 'evrak:$key',
      when: _short(day, now),
      day: day,
      title: came.length == 1
          ? _name(first)
          : '${_name(first)} ve ${came.length - 1} evrak',
      line: _case(key),
      place: _place(key),
      heading: notes.isEmpty ? '' : 'Bilmeniz gereken',
      text: notes.join(' '),
      linesTitle: came.length == 1 ? 'Yeni evrak' : 'Yeni evraklar',
      lines: [for (final d in came) _document(d, key)],
      source: _readLine(r),
      caseKey: key,
      // Those listed here alone: a slip only counted, or one too old to be
      // told, stays new until its case is opened.
      read: {
        for (final d in came)
          for (final k in [d.key, for (final a in d.attachments) a.key])
            if (r.fresh.contains(k)) k,
      },
      actions: [
        BriefingAction(BriefingDo.openDocument, 'Evrakı aç', target: first.key),
        _openCase(),
        if (ai) const BriefingAction(BriefingDo.askAi, 'Yapay zekâya sor'),
        if (decision != null)
          const BriefingAction(BriefingDo.addDeadline, 'Süre ekle'),
      ],
    );
  }

  String _name(UyapCaseDocument d) => d.type.trim().isNotEmpty
      ? d.type.trim()
      : d.description.trim().isNotEmpty
      ? d.description.trim()
      : 'Evrak';

  /// The document a notice's subject names last: "Antalya 5. İş Mahkemesi
  /// [2025/933] [Ara Karar]".
  static String _paper(String subject) {
    final last = RegExp(r'\[([^\[\]]+)\]\s*$').firstMatch(subject)?.group(1);
    // Most name the court and a number of UETS's there: no document.
    return last == null || RegExp(r'\d').hasMatch(last) ? '' : last.trim();
  }

  BriefingItem _tebligat(KeptNotice n, DateTime at) => BriefingItem(
    id: 'uets:${n.message.id}',
    when: _short(at, now),
    day: at,
    tone: BriefingTone.urgent,
    title: switch (_paper(n.message.subject)) {
      '' => 'Okunmamış tebligat',
      final paper => 'Okunmamış tebligat: $paper',
    },
    line: _case(n.caseKey).isEmpty ? n.message.sender : _case(n.caseKey),
    place: _place(n.caseKey, n.message.sender),
    heading: 'UETS',
    text: n.message.subject.isEmpty
        ? 'UETS kutunuzda açılmamış bir tebligat var.'
        : n.message.subject,
    source: 'UETS’ye ${briefingDay(at, now)} ${_clock(at)} geldi',
    caseKey: n.caseKey,
    actions: [
      BriefingAction(
        BriefingDo.openNotice,
        'Tebligatı aç',
        target: n.message.id,
      ),
      if (n.caseKey != null) _openCase(),
    ],
  );

  BriefingItem _moved(({String caseKey, DateTime at, DateTime noted}) g) {
    // Only one that came to the list with it, or since, took its place: a
    // hearing listed beside it all along did not move.
    final listed = db.hearingsListedAt(g.caseKey);
    final from = g.noted.subtract(const Duration(hours: 1));
    final other = _nextHearing(g.caseKey);
    final next = hearingsOf[g.caseKey]
        ?.where(
          (h) => h.at.isAfter(now) && (listed[h.key]?.isAfter(from) ?? false),
        )
        .firstOrNull;
    final old = '${briefingDay(g.at, now)} ${_clock(g.at)}';
    return BriefingItem(
      id: 'gun:${g.caseKey}:${g.at.toIso8601String()}',
      when: _short(g.noted, now),
      day: g.noted,
      tone: BriefingTone.soon,
      title: next == null
          ? 'Duruşma UYAP listesinden kalktı'
          : 'Duruşma günü değişti',
      line: _case(g.caseKey),
      place: _place(g.caseKey),
      heading: next == null ? 'Eski gün' : 'Yeni gün',
      text: next != null
          ? '$old yerine ${_dayAndWeekday(next.at, now)} ${_clock(next.at)}. '
                'Ajandanız güncellendi.'
          : '$old duruşması UYAP listesinde artık yok. '
                '${other == null ? 'Yeni bir gün de görünmüyor' : 'Dosyanın listedeki sıradaki duruşması ${_dayAndWeekday(other.at, now)} ${_clock(other.at)}'}. '
                'Dosyadan kontrol edin.',
      source: 'UYAP duruşma listesinden',
      caseKey: g.caseKey,
      hearing: next?.key,
      dismiss: ['gun:${g.caseKey}:${g.at.toIso8601String()}'],
      actions: [
        _openCase(),
        // The new day: the item's own is when the change was noticed.
        if (next != null)
          BriefingAction(
            BriefingDo.openHearing,
            'Ajandada gör',
            target: next.at.toIso8601String(),
          ),
        if (writable(g.caseKey))
          const BriefingAction(BriefingDo.messageClient, 'Müvekkile yaz'),
      ],
    );
  }

  /// The cases closed in the last month, as one: an office's enforcement
  /// files lapse by the dozen. All are listed: read, all are put aside.
  BriefingItem? _closed() {
    final found = <(String, DateTime, UyapCaseRecord)>[
      for (final e in records.entries)
        if (closedDay(e.value.details.state) case final day?
            when _daysTo(now, day) >= -30 &&
                _daysTo(now, day) <= 0 &&
                // Listed as open since: opened again, its own record not
                // yet read anew.
                (cases[e.key]?.status == null ||
                    isClosedStatus(cases[e.key]!.status!.value)) &&
                !done.contains('kapanan:${e.key}'))
          (e.key, day, e.value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    if (found.isEmpty) return null;
    final lapsed = found
        .where((f) => foldPhrase(f.$3.details.state).contains('takipsiz'))
        .length;
    final one = found.length == 1;
    String reason(String state) =>
        RegExp(r'\(([^()\d]+)\)').firstMatch(state)?.group(1)?.trim() ?? '';
    return BriefingItem(
      id: 'kapanan',
      when: _short(found.first.$2, now),
      day: found.first.$2,
      title: one ? 'Dosya kapandı' : '${found.length} dosya kapandı',
      line: one
          ? _case(found.single.$1)
          : lapsed == found.length
          ? 'Takipsizlikten'
          : lapsed > 0
          ? '$lapsed tanesi takipsizlikten'
          : 'Son 30 günde',
      place: one ? _place(found.single.$1) : 'Son 30 gün',
      heading: 'Durum',
      text: one
          ? 'UYAP dosyayı ${briefingDay(found.single.$2, now)} günü kapalı '
                'gösteriyor'
                '${reason(found.single.$3.details.state).isEmpty ? '' : ': ${reason(found.single.$3.details.state)}'}.'
          : 'UYAP bu dosyaları kapalı gösteriyor. Yenilenmesi gereken varsa '
                'dosyasından bakın.',
      linesTitle: one ? '' : 'Dosyalar',
      lines: one
          ? const []
          : [
              for (final f in found)
                BriefingLine(
                  _case(f.$1),
                  detail: [
                    briefingDay(f.$2, now),
                    reason(f.$3.details.state),
                  ].where((s) => s.isNotEmpty).join(', '),
                  caseKey: f.$1,
                ),
            ],
      source: 'UYAP dosya künyesinden',
      caseKey: one ? found.single.$1 : null,
      dismiss: [for (final f in found) 'kapanan:${f.$1}'],
      actions: [if (one) _openCase()],
    );
  }

  /// UYAP's notifications of the last week the lawyer has not marked in
  /// Folio. UYAP's own "read" is not asked: its page marks them all at
  /// once. One that only says a document came is left to the document.
  List<BriefingItem> _notices(Set<String> withDocuments) {
    final from = _on(-7);
    final byCase = <String, List<UyapNotice>>{};
    for (final n in db.uyapNotices(since: from)) {
      final at = n.sentAt;
      if (at == null || at.isBefore(from)) continue;
      if (n.rows.any((r) => r.localRead == true)) continue;
      final papers = const {
        UyapNoticeKind.decision,
        UyapNoticeKind.writ,
        UyapNoticeKind.report,
        UyapNoticeKind.other,
      }.contains(n.kind);
      if (papers && withDocuments.contains(n.caseKey)) continue;
      final money = n.kind == UyapNoticeKind.money;
      (byCase['${n.caseKey ?? n.key}|${money ? 'para' : n.kind.name}'] ??= [])
          .add(n);
    }
    return [
      for (final e in byCase.entries)
        () {
          final list = e.value;
          final n = list.first;
          final named = n.named;
          final where = _case(n.caseKey).isNotEmpty
              ? _case(n.caseKey)
              : named == null
              ? ''
              : '${named.number}, ${shortCourt(named.court)}';
          return BriefingItem(
            id: 'bildirim:${n.key}',
            when: _short(n.sentAt!, now),
            day: n.sentAt!,
            title: list.length == 1
                ? _sentenceCase(n.title)
                : '${_sentenceCase(n.title)} ve ${list.length - 1} bildirim',
            line: where.isEmpty ? 'UYAP bildirimi' : where,
            place: _place(n.caseKey, where),
            heading: 'UYAP bildirimi',
            text: n.body.isEmpty ? n.title : n.body,
            linesTitle: list.length == 1 ? '' : 'Öteki bildirimler',
            lines: [
              for (final o in list.skip(1))
                BriefingLine(
                  _sentenceCase(o.title),
                  detail: briefingDay(o.sentAt!, now),
                ),
            ],
            source:
                'UYAP ${briefingDay(n.sentAt!, now)} ${_clock(n.sentAt!)} bildirdi',
            caseKey: n.caseKey,
            notices: list,
            actions: [
              if (n.caseKey != null) _openCase(),
              BriefingAction(
                BriefingDo.openUyapNotices,
                'Bildirimi aç',
                target: n.signature,
              ),
            ],
          );
        }(),
    ];
  }

  /// UYAP writes some titles all in capitals.
  static String _sentenceCase(String s) {
    final t = s.trim();
    if (t.isEmpty || t != t.toUpperCase()) return t;
    return _capital(t.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase());
  }

  // The days.

  PortalHearing? _nextHearing(String key) =>
      hearingsOf[key]?.where((h) => h.at.isAfter(now)).firstOrNull;

  String _hearingDay(DateTime at) => switch (_daysTo(now, at)) {
    0 => 'bugün ${_clock(at)}',
    1 => 'yarın ${_clock(at)}',
    _ => '${_dayAndWeekday(at, now)} ${_clock(at)}',
  };

  /// Whether a deadline is kept for a decision of [since] in the case: an
  /// appeal's, decided on by the lawyer or not, or one they wrote. One of
  /// another paper (a report's), or of an earlier decision, says nothing of
  /// this one, taken off or not.
  bool _hasDeadline(String key, DateTime since) {
    bool reaches(DateTime day) => !day.isBefore(_dayOf(since));
    return deadlines.any((d) {
          final r = d.record;
          if (r.caseKey != key || r.state == 'eski') return false;
          final title = foldPhrase(r.title);
          // From the day it was served; its last day alone could be that of
          // a decision before this one.
          final day = r.startDay ?? d.day;
          return day != null &&
              const ['istinaf', 'temyiz', 'kanun yolu'].any(title.contains) &&
              reaches(DateTime.parse(day));
        }) ||
        _agenda.any(
          (i) =>
              i.kind == 'deadline' &&
              i.caseKey == key &&
              !_noticeDeadlines.contains(i.id) &&
              reaches(i.at!),
        );
  }

  late final _noticeDeadlines = {for (final d in deadlines) d.record.id};

  /// What is on the agenda from a month ago on, with a day.
  late final _agenda = [
    for (final i in db.agenda(from: _on(-31), to: _on(120)))
      if (i.at != null) i,
  ];

  List<BriefingGroup> _days() {
    final byDay = <int, List<(DateTime, BriefingItem)>>{};
    void add(int days, DateTime at, BriefingItem item) =>
        (byDay[days <= 0
                    ? 0
                    : days == 1
                    ? 1
                    : 2] ??=
                [])
            .add((at, item));

    // The hearings of the week; past it the next one, when the week has
    // none.
    final soon = [
      for (final h in hearings)
        if (_daysTo(now, h.at) <= 7) h,
    ];
    final coming = [
      for (final h in hearings)
        if (h.at.isAfter(now)) h,
    ];
    if (!soon.any((h) => h.at.isAfter(now)) && coming.isNotEmpty) {
      soon.add(coming.first);
    }
    for (final h in soon) {
      add(_daysTo(now, h.at), h.at, _hearing(h));
    }

    final office = {for (final t in tasks) t.id};
    for (final i in [..._agenda, ...tasks]) {
      if (i.done || i.at == null) continue;
      final days = _daysTo(now, i.at!);
      final deadline = i.kind == 'deadline';
      if (i.kind == 'note' && days < 0) continue;
      if (days > (deadline ? 14 : 7)) continue;
      // What was left undone does not stand before the day's hearings; a
      // deadline gone by does.
      final at = days < 0 && !deadline
          ? _on(1).subtract(const Duration(seconds: 1))
          : _sortTime(i);
      add(days, at, _agendaItem(i, days, office.contains(i.id)));
    }

    for (final d in deadlines) {
      if (d.onAgenda || !d.toReview || d.expired(now)) continue;
      if (d.record.state != 'aday' || d.record.ownership == 'olasiKarsi') {
        continue;
      }
      final day = d.day;
      if (day == null) continue;
      final at = DateTime.parse(day);
      final days = _daysTo(now, at);
      if (days > 30) continue;
      add(days, at.add(const Duration(hours: 23, minutes: 58)), _possible(d));
    }

    for (final (at, item) in _conflicts(coming)) {
      add(_daysTo(now, at), at.subtract(const Duration(minutes: 1)), item);
    }
    for (final (at, item) in _decisions()) {
      add(2, at, item);
    }

    List<BriefingItem> of(int n) {
      final list = byDay[n] ?? [];
      list.sort((a, b) {
        final t = a.$1.compareTo(b.$1);
        return t != 0 ? t : a.$2.id.compareTo(b.$2.id);
      });
      return [for (final e in list) e.$2];
    }

    final tomorrow = of(1), later = of(2);
    return [
      BriefingGroup(
        'Bugün',
        of(0),
        empty: 'Ajandanızda bugün için duruşma, süre ya da iş yok.',
      ),
      if (tomorrow.isNotEmpty) BriefingGroup('Yarın', tomorrow),
      if (later.isNotEmpty)
        BriefingGroup('Önümüzdeki günler', later, later: true),
    ];
  }

  /// A row without an hour stands at the end of its day.
  DateTime _sortTime(AgendaItem i) => i.allDay || i.kind == 'deadline'
      ? _dayOf(i.at!).add(const Duration(hours: 23, minutes: 59))
      : i.at!;

  BriefingItem _hearing(PortalHearing h) {
    final key = h.caseKey;
    final r = records[key];
    final days = _daysTo(now, h.at);
    final past = !h.at.isAfter(now);
    final minutes = [
      if (r != null)
        for (final d in r.documents)
          if (_minutes(d.type) && d.date != null) d,
    ]..sort((a, b) => b.date!.compareTo(a.date!));
    final ofToday = past
        ? minutes.where((d) => _daysTo(now, d.date!) == 0).firstOrNull
        : null;
    final last = minutes
        .where((d) => _dayOf(d.date!).isBefore(_dayOf(h.at)))
        .firstOrNull;
    final next = past ? _nextHearing(key) : null;
    final since = last == null
        ? const <UyapCaseDocument>[]
        : ([
            for (final d in r!.documents)
              if (d.date != null &&
                  _dayOf(d.date!).isAfter(_dayOf(last.date!)) &&
                  !routineDocument(d.type) &&
                  !_minutes(d.type))
                d,
          ]..sort((a, b) => b.date!.compareTo(a.date!)));
    final kind = (h.kind?.value ?? '').trim();
    final who = side(key);
    final said = h.isEHearing
        ? 'E-duruşma'
        : kind.isEmpty
        ? 'Duruşma'
        : _sentenceCase(kind);
    return BriefingItem(
      id: 'durusma:${h.key}',
      when: days <= 1 ? _clock(h.at) : _short(h.at, now),
      day: h.at,
      title: who.isEmpty
          ? said
          : '$said, ${who.replaceFirst(RegExp(r'\s*\([^)]*\)$'), '')}',
      line: [
        if (days > 1) _clock(h.at),
        '${h.number}, ${shortCourt(h.court)}',
      ].join(', '),
      place: _place(key, '${h.number}, ${shortCourt(h.court)}'),
      heading: past ? 'Duruşma saati geçti' : 'Önceki duruşma',
      text: past
          ? [
              ofToday == null
                  ? 'Bugünün zaptı evrak listesinde henüz görünmüyor.'
                  : 'Bugünün zaptı dosyada.',
              if (next != null)
                'Yeni gün ${_dayAndWeekday(next.at, now)} ${_clock(next.at)}.',
            ].join(' ')
          : r == null || r.documents.isEmpty
          ? 'Bu dosyanın evrak listesi henüz alınmadı.'
          : last == null
          ? 'Evrak listesinde önceki bir duruşma zaptı yok.'
          : '${_capital(briefingDay(last.date!, now))} tarihli zapt dosyada.',
      source: _readLine(r),
      linesTitle: past || since.isEmpty ? '' : 'O günden beri gelen evraklar',
      lines: past
          ? const []
          : [for (final d in since.take(5)) _document(d, key)],
      caseKey: key,
      hearing: h.key,
      actions: [
        _openCase(),
        if (ofToday ?? last case final d?)
          BriefingAction(BriefingDo.openDocument, 'Zaptı aç', target: d.key),
        const BriefingAction(BriefingDo.openHearing, 'Ajandada gör'),
        if (writable(key))
          const BriefingAction(BriefingDo.messageClient, 'Müvekkile yaz'),
      ],
    );
  }

  /// A deadline, a task or a note of the agenda.
  BriefingItem _agendaItem(AgendaItem i, int days, bool office) {
    final deadline = i.kind == 'deadline';
    final at = i.at!;
    final timed = !i.allDay && !deadline && (at.hour != 0 || at.minute != 0);
    final where = _case(i.caseKey);
    return BriefingItem(
      id: 'ajanda:${i.id}',
      when: days < 0
          ? 'Geçti'
          : days <= 1 && timed
          ? _clock(at)
          : _short(at, now),
      day: at,
      tone: days < 0 || (deadline && days <= 1)
          ? BriefingTone.urgent
          : deadline
          ? BriefingTone.soon
          : BriefingTone.plain,
      title: i.title,
      line: [
        if (days < 0) briefingDay(at, now),
        if (where.isNotEmpty)
          where
        else
          switch (i.kind) {
            'deadline' => 'Süre',
            'task' => 'Yapılacak iş',
            _ => 'Ajanda notu',
          },
      ].join(', '),
      place: _place(i.caseKey),
      heading: deadline || office ? 'Son gün' : 'Ajandanız',
      text: [
        deadline
            ? '${_dayAndWeekday(at, now)}.'
            : '${_dayAndWeekday(at, now)}${timed ? ' ${_clock(at)}' : ''}.',
        if (i.body.trim().isNotEmpty) i.body.trim(),
      ].join('\n'),
      source: office
          ? 'Büronun görevlerinden'
          : deadline
          ? 'Ajandanızdaki süre'
          : 'Ajandanızdan',
      caseKey: i.caseKey,
      agenda: office || i.kind == 'note' ? null : i,
      actions: [
        if (office) const BriefingAction(BriefingDo.openTasks, 'Görevi aç'),
        if (i.caseKey != null) _openCase(),
        if (!office) const BriefingAction(BriefingDo.openDay, 'Ajandada gör'),
      ],
    );
  }

  BriefingItem _possible(KeptDeadline d) {
    final r = d.record;
    final at = DateTime.parse(d.day!);
    final days = _daysTo(now, at);
    final start = r.startDay == null ? null : DateTime.parse(r.startDay!);
    final from = switch (r.startEvent) {
      'teblig' => 'Tebliğ günü',
      'ogrenme' => 'Öğrenme günü',
      'tefhim' => 'Tefhim günü',
      'ilan' => 'İlan günü',
      _ => 'Karar günü',
    };
    return BriefingItem(
      id: 'olasi:${r.id}',
      when: days < 0 ? 'Geçti' : _short(at, now),
      day: at,
      tone: days <= 1 ? BriefingTone.urgent : BriefingTone.soon,
      title: 'Olası süre: ${r.title}',
      line: _case(r.caseKey).isEmpty ? 'Onayınızı bekliyor' : _case(r.caseKey),
      place: _place(r.caseKey),
      heading: 'Onayınızı bekliyor',
      text:
          'Folio’nun hesabına göre son gün ${_dayAndWeekday(at, now)}. '
          '${start == null ? '' : '$from ${briefingDay(start, now)}. '}'
          'Siz onaylayana kadar ajandanıza girmez.',
      source: ['UETS tebligatından', if (r.law.isNotEmpty) r.law].join(', '),
      caseKey: r.caseKey,
      actions: [
        if (r.startDay != null)
          BriefingAction(
            BriefingDo.confirmDeadline,
            'Süreyi onayla',
            target: r.id,
          ),
        BriefingAction(
          BriefingDo.openNotice,
          'Tebligatı aç',
          target: r.noticeId,
        ),
        if (r.caseKey != null) _openCase(),
        BriefingAction(BriefingDo.notOurs, 'Bu süre bizim değil', target: r.id),
      ],
    );
  }

  /// Hearings of a month in different courts within two hours, a day's
  /// together.
  Iterable<(DateTime, BriefingItem)> _conflicts(
    List<PortalHearing> coming,
  ) sync* {
    final days = <DateTime, List<PortalHearing>>{};
    for (final h in coming) {
      if (_daysTo(now, h.at) <= 30) (days[_dayOf(h.at)] ??= []).add(h);
    }
    for (final e in days.entries) {
      final list = e.value..sort((a, b) => a.at.compareTo(b.at));
      final hit = <PortalHearing>{};
      for (var i = 1; i < list.length; i++) {
        final a = list[i - 1], b = list[i];
        if (foldPhrase(a.court) != foldPhrase(b.court) &&
            b.at.difference(a.at) < const Duration(hours: 2)) {
          hit.addAll([a, b]);
        }
      }
      if (hit.isEmpty) continue;
      final id = 'cakisma:${[for (final h in hit) h.key].join('+')}';
      if (done.contains(id)) continue;
      final apart = hit.last.at.difference(hit.first.at).inMinutes;
      yield (
        hit.first.at,
        BriefingItem(
          id: id,
          when: _short(e.key, now),
          day: e.key,
          tone: BriefingTone.soon,
          title: hit.length > 2
              ? '${_capital(_count(hit.length))} duruşma birbirine yakın'
              : apart == 0
              ? 'İki duruşma aynı saatte'
              : 'İki duruşma ${apart < 60
                    ? '$apart dakika'
                    : apart % 60 == 0
                    ? '${apart ~/ 60} saat'
                    : '${apart ~/ 60} saat ${apart % 60} dakika'} arayla',
          line: '${briefingDay(e.key, now)}, farklı mahkemeler',
          place: _dayAndWeekday(e.key, now),
          heading: 'Çakışma olabilir',
          text: 'Aynı gün, iki saatten yakın ve farklı mahkemelerde.',
          linesTitle: 'Duruşmalar',
          lines: [
            for (final h in hit)
              BriefingLine(
                '${_clock(h.at)}, ${shortCourt(h.court)}',
                detail: h.number,
                caseKey: h.caseKey,
              ),
          ],
          source: 'UYAP duruşma listesinden',
          dismiss: [id],
          actions: const [BriefingAction(BriefingDo.openDay, 'Ajandada gör')],
        ),
      );
    }
  }

  static final _decides = RegExp(r'karar|hüküm', caseSensitive: false);

  /// The decisions of two months no deadline is kept for. Not said to be
  /// served: that is not known.
  Iterable<(DateTime, BriefingItem)> _decisions() sync* {
    for (final e in records.entries) {
      UyapCaseDocument? last;
      for (final d in e.value.documents) {
        // Asked of every document kept, tens of thousands: the cheapest
        // question first.
        if (!_decides.hasMatch(d.type) || !decisionDocument(d.type)) continue;
        final at = d.date;
        if (at == null) continue;
        final days = _daysTo(now, at);
        if (days < -60 || days > 0) continue;
        if (last == null || at.isAfter(last.date!)) last = d;
      }
      if (last == null || _hasDeadline(e.key, last.date!)) continue;
      if (_warned.contains((e.key, last.key))) continue;
      final id = 'karar:${e.key}:${last.key}';
      if (done.contains(id)) continue;
      yield (
        DateTime(9999).subtract(now.difference(last.date!)),
        BriefingItem(
          id: id,
          when: _short(last.date!, now),
          day: last.date,
          tone: BriefingTone.soon,
          title: 'Karar var, süre kaydı yok',
          line: _case(e.key),
          place: _place(e.key),
          heading: _name(last),
          text:
              '${briefingDay(last.date!, now)} tarihli karar için Folio’da '
              'kayıtlı bir süre yok. Süre, kararın size tebliğiyle başlar; '
              'henüz tebliğ edilmemiş olabilir.',
          source: _readLine(e.value),
          caseKey: e.key,
          dismiss: [id],
          actions: [
            BriefingAction(
              BriefingDo.openDocument,
              'Kararı aç',
              target: last.key,
            ),
            const BriefingAction(BriefingDo.addDeadline, 'Süre ekle'),
            _openCase(),
          ],
        ),
      );
    }
  }

  // The sentence.

  List<BriefingPiece> _sentence(
    List<BriefingItem> news,
    List<BriefingGroup> groups,
    bool stale,
  ) {
    final out = <BriefingPiece>[];
    if (readAt == null) {
      if (cases.isEmpty) {
        return const [
          BriefingPiece(
            'UYAP’a bağlandığınızda dosyalarınızdaki yenilikler, duruşmalar '
            've süreler burada görünür.',
          ),
        ];
      }
    } else if (stale) {
      final days = -_daysTo(now, readAt!);
      out.add(
        BriefingPiece(
          'UYAP en son ${days <= 1 ? 'dün' : briefingDay(readAt!, now)} '
          '${_clock(readAt!)} okundu. ',
        ),
      );
    }

    final withNews = {
      for (final i in news)
        if (i.caseKey != null) i.caseKey!,
    }.length;
    if (withNews > 0) {
      out.addAll([
        BriefingPiece('${_capital(_count(withNews))} dosyanızda '),
        BriefingPiece('yenilik', item: news.first.id),
        const BriefingPiece(' var. '),
      ]);
    } else if (news.isNotEmpty) {
      out.addAll([
        BriefingPiece(
          '${_capital(_count(news.length))} yeni bildiriminiz',
          item: news.first.id,
        ),
        const BriefingPiece(' var. '),
      ]);
    }

    final todays = [
      for (final i in groups.first.items)
        if (i.hearing != null) i,
    ];
    final left = [
      for (final i in todays)
        if (i.day!.isAfter(now)) i,
    ];
    final due = [
      for (final i in groups.first.items)
        if (i.agenda?.kind == 'deadline' && _daysTo(now, i.day!) == 0) i,
    ];
    final late = [
      for (final i in groups.first.items)
        if (i.agenda?.kind == 'deadline' && _daysTo(now, i.day!) < 0) i,
    ];
    if (left.isNotEmpty) {
      final n = left.length;
      out.addAll([
        const BriefingPiece('Bugün '),
        BriefingPiece(
          todays.length > n
              ? '${_count(n)} duruşmanız daha'
              : '${_count(n)} duruşmanız',
          item: left.first.id,
        ),
        BriefingPiece(
          n == 1
              ? ' var, ${_clock(left.first.day!)}${_at(left.first.day!)}. '
              : ' var, ilki ${_clock(left.first.day!)}${_at(left.first.day!)}. ',
        ),
      ]);
    } else if (todays.isNotEmpty) {
      out.addAll([
        const BriefingPiece('Bugünkü '),
        BriefingPiece(
          todays.length == 1
              ? 'duruşmanızın'
              : '${_count(todays.length)} duruşmanın',
          item: todays.first.id,
        ),
        const BriefingPiece(' saati geçti. '),
      ]);
    }
    if (due.isNotEmpty) {
      out.addAll([
        BriefingPiece(
          due.length == 1 ? 'Bir süre' : '${_capital(_count(due.length))} süre',
          item: due.first.id,
          urgent: true,
        ),
        const BriefingPiece(' bugün doluyor. '),
      ]);
    }
    if (late.isNotEmpty) {
      out.addAll([
        BriefingPiece(
          '${_capital(_count(late.length))} sürenin',
          item: late.first.id,
          urgent: true,
        ),
        const BriefingPiece(' günü geçti, tamamlanmadı. '),
      ]);
    }
    if (todays.isEmpty) {
      final next = [
        for (final g in groups)
          for (final i in g.items)
            if (i.hearing != null) i,
      ].firstOrNull;
      if (due.isEmpty && late.isEmpty) {
        out.add(const BriefingPiece('Bugün duruşmanız ve dolan süreniz yok. '));
      } else {
        out.add(const BriefingPiece('Bugün duruşmanız yok. '));
      }
      if (next != null) {
        out.addAll([
          const BriefingPiece('Sıradaki duruşma '),
          BriefingPiece(_hearingDay(next.day!), item: next.id),
          const BriefingPiece('.'),
        ]);
      }
    }
    return out;
  }

  /// "’de", "’da", "’te", "’ta" after a clock, as its last number is read.
  static String _at(DateTime t) {
    final n = t.minute == 0 ? t.hour : t.minute;
    final last = n % 10 != 0 ? n % 10 : -n;
    return switch (last) {
      1 || 2 || 7 || 8 => '’de',
      3 || 4 || 5 => '’te',
      6 || 9 => '’da',
      -10 => '’da',
      -20 => '’de',
      -30 => '’da',
      -40 => '’ta',
      -50 => '’de',
      _ => '’da',
    };
  }
}
