import '../uyap/uyap_case_store.dart';
import 'case_sections.dart';
import 'hearing_sync.dart' show hearingsAhead;
import 'observed.dart';
import 'portal_channel.dart';
import 'portal_case.dart';
import 'portal_database.dart';
import 'portal_hearing.dart';
import 'portal_sync.dart' show PortalSync, isClosedStatus;

/// "dd/MM/yyyy HH:mm", as the web writes a case's next hearing. Null
/// without a time: a day alone is no hearing to go to.
DateTime? recordHearingTime(String? raw) {
  final m = RegExp(r'^(\d{1,2})[./](\d{1,2})[./](\d{4})\s+(\d{1,2}):(\d{2})')
      .firstMatch((raw ?? '').trim());
  if (m == null) return null;
  int g(int i) => int.parse(m.group(i)!);
  if (g(2) < 1 || g(2) > 12 || g(4) > 23 || g(5) > 59) return null;
  final at = DateTime(g(3), g(2), g(1), g(4), g(5));
  return at.month == g(2) ? at : null;
}

/// The day a closed case was closed, as its state says it: "Kapalı
/// (Takipsizlik)(01/12/2026)". Null when it does not.
DateTime? closedDay(String state) {
  if (!isClosedStatus(state)) return null;
  final m = RegExp(r'(\d{1,2})[./](\d{1,2})[./](\d{4})').firstMatch(state);
  if (m == null) return null;
  final at = DateTime(
    int.parse(m.group(3)!),
    int.parse(m.group(2)!),
    int.parse(m.group(1)!),
  );
  return at.month == int.parse(m.group(2)!) ? at : null;
}

/// What the web said in a case's own particulars, read at [readAt], that
/// the lists do not say: that it is closed (the list of open cases only
/// stops naming it), and a hearing the list of hearings has not given.
///
/// Only for what the web itself read: a record UYAP Mobil read keeps the
/// web's particulars from before. True when anything kept changed.
bool keepRecordFacts(
  PortalDatabase db,
  PortalCase? kase,
  UyapCaseRecord record,
  DateTime readAt, {
  DateTime? now,
}) {
  if (kase == null) return false;
  final at = readAt.toUtc();
  var changed = false;

  final state = record.details.state.trim();
  final status = kase.status;
  if (state.isNotEmpty &&
      isClosedStatus(state) != isClosedStatus(status?.value) &&
      (status == null || at.isAfter(status.at))) {
    final before = <String>{};
    db.mergeCases([
      PortalCase(
        key: kase.key,
        number: kase.number,
        court: kase.court,
        family: kase.family,
        status: Observed(state, PortalChannel.uyapWeb, at),
      ),
    ], changed: before);
    changed = before.isNotEmpty;
  }

  final day = recordHearingTime(record.details.hearing);
  final today = now ?? DateTime.now();
  if (day != null && day.isAfter(today) && !isClosedStatus(state)) {
    // A list read since, over that day, would have named it.
    // How far a list reached goes by the day it was read, not today: a day
    // three months off comes near without having been asked for.
    bool listedOver(String key, int from, int to) {
      final read = DateTime.tryParse(db.meta('$key:uyapWeb') ?? '')?.toLocal();
      if (read == null || !read.toUtc().isAfter(at)) return false;
      DateTime on(int n) => DateTime(read.year, read.month, read.day + n);
      return !day.isBefore(on(from)) && day.isBefore(on(to + 1));
    }

    final covered =
        listedOver('hearings_at', 0, 90) ||
        listedOver('hearings_far_at', 91, hearingsAhead);
    final one = PortalHearing.create(
      number: kase.number,
      court: kase.court,
      at: day,
      channel: PortalChannel.uyapWeb,
    );
    if (!covered &&
        !db.hearings(caseKey: one.caseKey).any((h) => h.key == one.key)) {
      db.mergeHearings(
        PortalChannel.uyapWeb,
        day,
        day,
        [one],
        // One case's own word: it takes no other hearing off.
        complete: false,
      );
      changed = true;
    }
  }
  return changed;
}

/// [keepRecordFacts] of every kept record: those an earlier Folio read, or
/// another own device. Each at the time the web last read its particulars.
bool catchUpWithRecords(PortalDatabase db, List<UyapCaseRecord> records) {
  final cases = db.cases();
  var changed = false;
  for (final record in records) {
    final d = record.details;
    if (d.state.isEmpty && d.hearing == null) continue;
    final key = caseKey(record.number, record.court);
    final kase = cases[key];
    if (kase == null) continue;
    final read = db
        .sections(key)
        .where(
          (s) =>
              s.section == CaseSection.particulars &&
              s.channel == PortalChannel.uyapWeb,
        )
        .map((s) => s.succeeded)
        .firstOrNull;
    final at =
        read ??
        DateTime.tryParse(db.meta(PortalSync.webCheckedKey(key)) ?? '') ??
        record.fetchedAt;
    if (keepRecordFacts(db, kase, record, at)) changed = true;
  }
  return changed;
}
