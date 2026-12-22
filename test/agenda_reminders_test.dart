import 'package:evrak_convert/services/legal/deadlines/deadline_service.dart';
import 'package:evrak_convert/services/legal/deadlines/legal_day.dart';
import 'package:evrak_convert/services/legal/deadlines/mahkeme_kategori.dart';
import 'package:evrak_convert/services/legal/deadlines/sure_katalogu.dart';
import 'package:evrak_convert/services/portal/agenda_ics.dart';
import 'package:evrak_convert/services/portal/agenda_reminders.dart';
import 'package:evrak_convert/services/portal/observed.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/portal/portal_hearing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 10, 27, 14, 20);
  late PortalDatabase db;
  setUp(() => db = PortalDatabase.memory());
  tearDown(() => db.dispose());

  void item(
    String kind,
    DateTime at, {
    bool allDay = true,
    bool done = false,
    bool secret = false,
  }) => db.saveAgenda(
    AgendaItem(
      id: AgendaItem.newId(),
      kind: kind,
      title: 'Cevap dilekçesi',
      at: at,
      allDay: allDay,
      done: done,
      secret: secret,
      updated: now,
    ),
  );

  PortalHearing hearing(DateTime at, {String? result}) => PortalHearing(
    key: hearingKey('2026/1', 'Ankara 1. İş Mahkemesi', at),
    caseKey: 'k',
    number: '2026/1',
    court: 'Ankara 1. İş Mahkemesi',
    at: at,
    result: result == null
        ? null
        : Observed(result, PortalChannel.uyapWeb, now.toUtc()),
  );

  test('a deadline added by hand is told 7, 3, 1 and 0 days before and the '
      'day after, each once', () {
    item('deadline', DateTime(2026, 11, 3));
    String? told(DateTime at) => AgendaReminders.due(db, at).firstOrNull?.title;
    expect(told(now), '7 gün sonra son gün');
    expect(told(now), isNull);
    expect(told(DateTime(2026, 10, 29, 9)), isNull);
    expect(told(DateTime(2026, 10, 31, 9)), '3 gün sonra son gün');
    expect(told(DateTime(2026, 11, 2, 9)), '1 gün sonra son gün');
    expect(told(DateTime(2026, 11, 3, 9)), 'Bugün son gün');
    expect(told(DateTime(2026, 11, 4, 9)), 'Süre doldu');
    expect(told(DateTime(2026, 11, 5, 9)), isNull);
  });

  test('one done is not told of, and a secret one not named', () {
    item('deadline', DateTime(2026, 10, 28), done: true);
    expect(AgendaReminders.due(db, now), isEmpty);
    item('deadline', DateTime(2026, 10, 28), secret: true);
    expect(AgendaReminders.due(db, now).single.body, isNot(contains('Cevap')));
  });

  test('work with an hour set is told an hour before, by this device’s '
      'clock', () {
    item('task', DateTime(2026, 10, 27, 13), allDay: false);
    final here = DateTime(2026, 10, 27, 11, 30);
    expect(AgendaReminders.nextWork(db, here), DateTime(2026, 10, 27, 12));
    expect(AgendaReminders.due(db, now, here: here), isEmpty);
    expect(
      AgendaReminders.due(
        db,
        now,
        here: DateTime(2026, 10, 27, 12),
      ).single.title,
      '1 saat sonra 13:00',
    );
  });

  test('a cancelled hearing is not told of, and is cancelled in the '
      'calendar file, without an alarm', () {
    final off = hearing(DateTime(2026, 10, 28, 10), result: 'İptal edildi');
    db.mergeHearings(PortalChannel.uyapWeb, DateTime(2026), DateTime(2027), [
      off,
    ], complete: true);
    expect(AgendaReminders.due(db, now), isEmpty);
    expect(AgendaReminders.nextHearing(db, now), isNull);
    final file = calendarFile([hearingEvent(off)], alarms: const [60]);
    expect(file, contains('STATUS:CANCELLED'));
    expect(file, isNot(contains('VALARM')));
  });

  test('a hearing’s hour is Turkey’s, wherever the device is', () {
    final at = DateTime(2026, 10, 28, 10);
    expect(turkeyInstant(at), DateTime.utc(2026, 10, 28, 7));
    expect(
      turkeyClock(DateTime.utc(2026, 10, 28, 22, 30)),
      DateTime(2026, 10, 29, 1, 30),
    );
    expect(
      calendarFile([hearingEvent(hearing(at))]),
      contains('DTSTART:20261028T070000Z'),
    );
  });

  test('a time a criminal court gave, served in the recess: the earlier day '
      'is said too, and it is not given as certain', () {
    final one = DeadlineService.computeFromOzelSure(
      baslangic: DateTime(2026, 8, 3),
      kategori: MahkemeKategorisi.ceza,
      now: DateTime(2026, 8, 3),
      sure: const YasalSure(
        ad: 'Beyan',
        miktar: 15,
        kanunMaddesi: 'Zarftaki ihtar',
        nitelik: SureNiteligi.hakim,
      ),
    ).items.single;
    expect(one.dayanakNotlari.join(), contains('18.08.2026'));
    expect(one.guven, isNot(SureGuveni.yuksek));
  });
}
