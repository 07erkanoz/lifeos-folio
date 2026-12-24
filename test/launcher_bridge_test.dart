import 'dart:convert';
import 'dart:io';

import 'package:evrak_convert/services/launcher/launcher_bridge.dart';
import 'package:evrak_convert/services/office/office_task.dart';
import 'package:evrak_convert/services/portal/observed.dart';
import 'package:evrak_convert/services/portal/portal_case.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/portal/portal_hearing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// What LifeOS Launcher's briefing may see. Names and numbers are made up.
void main() {
  const number = '2025/412';
  const court = 'Ankara 4. Asliye Ticaret Mahkemesi';
  final key = caseKey(number, court);
  final now = DateTime(2026, 12, 10, 10, 42);
  late PortalDatabase db;

  PortalHearing hearing(DateTime at) => PortalHearing(
    key: hearingKey(number, court, at),
    caseKey: key,
    number: number,
    court: court,
    at: at,
    kind: Observed('Bilirkişi incelemesi', PortalChannel.uyapWeb, now),
  );

  setUp(() {
    db = PortalDatabase.memory();
    db.mergeCases(
      [PortalCase(key: key, number: number, court: court)],
      portfolio: true,
      baseline: true,
    );
    db.setRepresentation(key, const [(ad: 'SELİN KARATAŞ', rol: 'Davacı')]);
    db.mergeHearings(PortalChannel.uyapWeb, DateTime(2026), DateTime(2028), [
      hearing(DateTime(2026, 12, 17, 10, 30)),
      hearing(DateTime(2026, 12, 9, 9)),
      hearing(DateTime(2027, 3, 1, 9)),
    ], complete: true);
  });
  tearDown(() => db.dispose());

  List<Map<String, Object?>> rows(Map<String, Object?> s) => [
    for (final r in s['satirlar']! as List) (r as Map).cast<String, Object?>(),
  ];

  test('hearings of the next 30 days, no client named', () {
    final s = LauncherBridge.summary(db, now);
    final r = rows(s).single;
    expect(r['TUR'], 'durusma');
    expect(r['BASLIK'], court);
    expect(r['ALT'], '$number · Bilirkişi incelemesi');
    expect(r['SAATLI'], 1);
    expect(jsonEncode(s).toUpperCase(), isNot(contains('KARATAŞ')));
  });

  test('office tasks: open ones with a day, late ones too', () {
    OfficeTask task(String id, DateTime? due) => OfficeTask(
      id: id,
      title: 'İş $id',
      by: 'd1',
      byName: 'Av. Deniz Kaya',
      assignees: const {'d2': 'Stajyer'},
      createdAt: DateTime(2026, 12, 1),
      due: due,
      priority: TaskPriority.normal,
      cases: [TaskCase(caseKey: key, number: number, court: court)],
      events: const [],
    );
    final s = LauncherBridge.summary(
      db,
      now,
      tasks: [task('a', DateTime(2026, 12, 8)), task('b', null)],
    );
    expect([for (final r in rows(s)) r['BASLIK']], ['İş a', court]);
    expect(jsonEncode(s), isNot(contains('Stajyer')));
  });

  test('written only while it is on and the launcher is there', () async {
    final dir = await Directory.systemTemp.createTemp('launcher-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'launcher', 'ozet.json'));
    Future<void> run({bool installed = true}) =>
        LauncherBridge.runOnce(db, now: now, installed: installed, into: dir);

    await run();
    expect(file.existsSync(), isFalse, reason: 'off by default');
    LauncherBridge.setGives(db, true);
    await run();
    expect(file.existsSync(), isTrue);
    await run(installed: false);
    expect(file.existsSync(), isFalse);
    await run();
    LauncherBridge.setGives(db, false);
    await run();
    expect(file.existsSync(), isFalse);
  });
}
