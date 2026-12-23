import '../editor/suggestions/phrases.dart' show foldPhrase;
import 'uyap_case_data.dart';

/// Documents that came new to a case already kept here: read of UYAP in a
/// sync, or by another of the person's own devices.
class CaseNews {
  const CaseNews({
    required this.court,
    required this.number,
    required this.documents,
  });

  final String court, number;

  /// The documents themselves, not what is attached to them.
  final List<UyapCaseDocument> documents;
}

/// Whether a document of [type] is the clerk's paperwork (a service slip, a
/// receipt), of which a case has hundreds: counted, not told one by one.
bool routineDocument(String type) {
  final t = foldPhrase(type);
  return const [
    'mazbata',
    'tebligat',
    'makbuz',
    'dekont',
    'reddiyat',
    'tahsilat',
    'sablon',
    'barkod',
    'harc tahsil',
  ].any(t.contains);
}

/// How long before the last reading a document may have been approved and
/// still be taken for one that came since: some are shown to counsel late.
const _late = Duration(days: 30);

/// How many older ones may appear at once and still be new to the lawyer
/// (a hidden document shown now). More than that is the list come whole,
/// from the other portal or after one given in part, not news.
const _flood = 10;

/// The keys of [now]'s documents that came since [before] was read at
/// [readAt].
///
/// A list that was empty before was most often not read yet (the setup
/// reads the parties first): only what was approved since is new in it.
Set<String> newDocuments(
  List<UyapCaseDocument> before,
  DateTime readAt,
  List<UyapCaseDocument> now,
) {
  final known = {
    for (final d in before) ...[d.key, for (final a in d.attachments) a.key],
  };
  final came = [
    for (final d in now)
      if (!known.contains(d.key)) d,
  ];
  if (known.isEmpty) return approvedSince(came, readAt);
  final from = readAt.subtract(_late);
  bool old(UyapCaseDocument d) => d.date?.isBefore(from) ?? false;
  final whole = came.where(old).length > _flood;
  final attached = [
    for (final d in now)
      if (known.contains(d.key))
        for (final a in d.attachments)
          if (!known.contains(a.key)) a.key,
  ];
  return {
    for (final d in came)
      if (!whole || !old(d)) ..._withAttachments(d),
    if (attached.length <= _flood) ...attached,
  };
}

/// The keys of [documents] approved on the day of [at] or the one before
/// it, or later: UYAP gives the day alone.
Set<String> approvedSince(List<UyapCaseDocument> documents, DateTime at) {
  final from = DateTime(at.year, at.month, at.day - 1);
  return {
    for (final d in documents)
      if (d.date?.isBefore(from) == false) ..._withAttachments(d),
  };
}

Iterable<String> _withAttachments(UyapCaseDocument d) => [
  d.key,
  for (final a in d.attachments) a.key,
];

/// The documents among [fresh] worth a word: a few, approved lately, none
/// of them the clerk's paperwork.
List<UyapCaseDocument> newsOf(
  List<UyapCaseDocument> documents,
  Set<String> fresh,
  DateTime now,
) {
  final from = now.subtract(_late);
  return [
    for (final d in documents)
      if (fresh.contains(d.key) &&
          !routineDocument(d.type) &&
          !(d.date?.isBefore(from) ?? false))
        d,
  ];
}
