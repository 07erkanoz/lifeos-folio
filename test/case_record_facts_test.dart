import 'package:evrak_convert/services/portal/case_record_facts.dart';
import 'package:evrak_convert/services/portal/observed.dart';
import 'package:evrak_convert/services/portal/portal_case.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/portal/portal_hearing.dart';
import 'package:evrak_convert/services/portal/portal_sync.dart';
import 'package:evrak_convert/services/uyap/uyap_case_data.dart';
import 'package:evrak_convert/services/uyap/uyap_case_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const court = 'Antalya 5. İcra Dairesi', number = '2025/100';
  final key = caseKey(number, court);
  final now = DateTime(2026, 12, 24, 10);
  late PortalDatabase db;

  PortalCase kase(String status, DateTime at) => PortalCase(
    key: key,
    number: number,
    court: court,
    status: Observed(status, PortalChannel.uyapWeb, at.toUtc()),
  );
  UyapCaseRecord record({String state = '', String? hearing}) => UyapCaseRecord(
    court: court,
    number: number,
    fetchedAt: now,
    details: UyapCaseDetails(state: state, hearing: hearing),
  );
  bool keep(UyapCaseRecord r, DateTime at) =>
      keepRecordFacts(db, db.caseOf(key), r, at, now: now);

  setUp(() {
    db = PortalDatabase.memory();
    db.mergeCases([kase('Açık', DateTime(2026, 11, 1))]);
  });
  tearDown(() => db.dispose());

  test('a case its own particulars say is closed is no longer open', () {
    final closed = record(state: 'Kapalı (Takipsizlik)(01/12/2026)');
    expect(keep(closed, DateTime(2026, 12, 2)), isTrue);
    expect(isClosedStatus(db.caseOf(key)!.status!.value), isTrue);
    // Said again, nothing changes.
    expect(keep(closed, DateTime(2026, 12, 3)), isFalse);
    // Listed as open since: opened again, and the old record is no news.
    db.mergeCases([kase('Açık', DateTime(2026, 12, 10))]);
    expect(keep(closed, DateTime(2026, 12, 3)), isFalse);
    expect(db.caseOf(key)!.status!.value, 'Açık');
    // A case not in the portfolio is not put there.
    expect(keepRecordFacts(db, null, closed, now), isFalse);
  });

  test('a record older than the list says nothing against it', () {
    final closed = record(state: 'Kapalı');
    expect(keep(closed, DateTime(2026, 10, 1)), isFalse);
    expect(db.caseOf(key)!.status!.value, 'Açık');
  });

  test('a hearing only the particulars name comes to the agenda', () {
    expect(keep(record(hearing: '21/04/2027 09:25'), now), isTrue);
    expect(db.hearings().single.at, DateTime(2027, 4, 21, 9, 25));
    expect(keep(record(hearing: '21/04/2027 09:25'), now), isFalse);
  });

  test('not one the list, read since, no longer names', () {
    final read = DateTime(2026, 12, 1);
    db.setMeta('hearings_at:uyapWeb', DateTime(2026, 12, 20).toIso8601String());
    expect(keep(record(hearing: '15/01/2027 09:25'), read), isFalse);
    // The near list says nothing of a day past its reach.
    expect(keep(record(hearing: '21/04/2027 09:25'), read), isTrue);
    db.mergeHearings(PortalChannel.uyapWeb, DateTime(2027), DateTime(2028), [
      PortalHearing.create(
        number: '2025/7',
        court: court,
        at: DateTime(2027, 5, 1, 9),
      ),
    ], complete: true);
    db.setMeta(
      'hearings_far_at:uyapWeb',
      DateTime(2026, 12, 20).toIso8601String(),
    );
    expect(keep(record(hearing: '21/04/2027 09:25'), read), isFalse);
  });

  test('a list\'s reach goes by the day it was read', () {
    // Read on the 1st: the near list reached 1 March 2027, not the 20th,
    // though that is within three months by now.
    final read = DateTime(2026, 11, 30);
    db.setMeta('hearings_at:uyapWeb', DateTime(2026, 12, 1).toIso8601String());
    expect(keep(record(hearing: '01/03/2027 09:25'), read), isFalse);
    expect(keep(record(hearing: '20/03/2027 09:25'), read), isTrue);
    // The far one, read that day too, had asked for it.
    db.setMeta(
      'hearings_far_at:uyapWeb',
      DateTime(2026, 12, 1).toIso8601String(),
    );
    expect(keep(record(hearing: '22/03/2027 09:25'), read), isFalse);
  });

  test('a past hearing, a day without a time and a closed case give none', () {
    expect(keep(record(hearing: '01/12/2026 09:25'), now), isFalse);
    expect(keep(record(hearing: '21/04/2027'), now), isFalse);
    keep(record(state: 'Kapalı', hearing: '21/04/2027 09:25'), now);
    expect(db.hearings(), isEmpty);
  });

  test('the day a case was closed', () {
    expect(
      closedDay('Kapalı (Takipsizlik)(01/12/2026)'),
      DateTime(2026, 12, 1),
    );
    expect(closedDay('Kapalı'), isNull);
    expect(closedDay('Açık (01/12/2026)'), isNull);
  });
}
