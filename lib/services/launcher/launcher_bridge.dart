import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../hat/hat_bridge.dart';
import '../office/office_network.dart';
import '../office/office_task.dart';
import '../portal/portal_database.dart';

/// What LifeOS Launcher (com.erkan.lifeos.launcher) shows in its briefing:
/// the hearings, deadlines and things to do ahead. Off unless turned on.
///
/// Written to `launcher/ozet.json` in Folio's own folder; Android's
/// `LauncherSaglayici` gives it to the launcher alone (its package and
/// signature checked), Folio running or not.
///
/// A home screen is seen by whoever is near: no client's or other side's
/// name is written, no money and nothing marked secret.
class LauncherBridge {
  LauncherBridge._();

  static const _onKey = 'launcher_bilgi';
  static const _hereKey = 'launcher_kurulu';
  static const _channel = MethodChannel('lifeos_evrak/documents');

  /// How far ahead it goes.
  static const days = 30;

  /// The launcher is on this phone, signed as ours (last asked).
  static bool here = false;

  @visibleForTesting
  static bool? hereForTest;

  static Future<bool> lookHere(PortalDatabase? db) async {
    if (hereForTest case final given?) return here = given;
    if (!Platform.isAndroid) return here = false;
    try {
      here = await _channel.invokeMethod<bool>('launcherKurulu') ?? false;
      db?.setMeta(_hereKey, here ? '1' : '0');
    } catch (_) {
      // The background task cannot ask: as it was last seen.
      here = db?.meta(_hereKey) == '1';
    }
    return here;
  }

  static bool gives(PortalDatabase db) => db.meta(_onKey) == '1';
  static void setGives(PortalDatabase db, bool on) =>
      db.setMeta(_onKey, on ? '1' : '0');

  static Map<String, Object?> summary(
    PortalDatabase db,
    DateTime now, {
    List<OfficeTask> tasks = const [],
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final end = today.add(const Duration(days: days + 1));
    final cases = db.cases();
    final rows = <Map<String, Object?>>[];
    void add(String kind, DateTime at, String title, List<String> under, {bool timed = false}) {
      if (title.trim().isEmpty || !at.isBefore(end)) return;
      rows.add({
        'TUR': kind,
        'ZAMAN_MS': at.millisecondsSinceEpoch,
        'SAATLI': timed ? 1 : 0,
        'BASLIK': title.trim(),
        'ALT': under.where((s) => s.trim().isNotEmpty).join(' · '),
        'TUTAR': '',
      });
    }

    for (final h in db.hearings(from: now, to: end)) {
      add('durusma', h.at, h.court, [h.number, h.kind?.value ?? 'Duruşma'], timed: true);
    }
    for (final d in db.deadlines(decidedOnly: true)) {
      final day = DateTime.tryParse(d.day ?? '');
      if (day == null || !d.onAgenda || (d.user?.done ?? false)) continue;
      if (day.isBefore(today)) continue;
      final own = (d.user?.titleOverride ?? '').trim();
      final kase = cases[d.record.caseKey];
      add('sure', day, own.isNotEmpty ? own : d.record.title, [kase?.number ?? '', kase?.court ?? '']);
    }
    for (final a in db.agenda()) {
      final at = a.at;
      if (a.kind != 'task' || a.done || a.secret || at == null) continue;
      add('is', at, a.title, [cases[a.caseKey]?.number ?? ''], timed: !a.allDay);
    }
    for (final t in tasks) {
      final due = t.dueDay;
      if (!t.open || due == null) continue;
      add('is', due, t.title, [t.cases.firstOrNull?.number ?? '']);
    }
    rows.sort((a, b) => (a['ZAMAN_MS']! as int).compareTo(b['ZAMAN_MS']! as int));
    return {'GUNCELLEME_MS': now.millisecondsSinceEpoch, 'satirlar': rows};
  }

  /// Written now, or taken away when it is off or the launcher is gone.
  static Future<void> runOnce(
    PortalDatabase db, {
    DateTime? now,
    bool? installed,
    Directory? into,
  }) async {
    final root = into ?? (await HatBridge.folder())?.parent;
    if (root == null) return;
    final file = File(p.join(root.path, 'launcher', 'ozet.json'));
    if (!gives(db) || !(installed ?? db.meta(_hereKey) == '1')) {
      if (await file.exists()) await file.delete();
      return;
    }
    List<OfficeTask> tasks = const [];
    try {
      tasks = OfficeNetwork.instance.tasks.all;
    } catch (_) {}
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.yaziliyor');
    await tmp.writeAsString(
      jsonEncode(summary(db, now ?? DateTime.now(), tasks: tasks)),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}
