import 'package:evrak_convert/services/portal/hearing_sync.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const web = PortalChannel.uyapWeb;
  const mobile = PortalChannel.uyapMobile;
  final asked = DateTime.utc(2026, 10, 6, 8);

  Map<String, Object?> row({
    String at = '06.10.2026 09:20:00',
    String number = '2025/412',
    String kind = 'Ön İnceleme Duruşması',
    String id = '1001',
  }) => {
    'tarihSaat': at,
    'kayitId': id,
    'dosyaNo': number,
    'yerelBirimAd': 'Antalya 3. Asliye Hukuk Mahkemesi',
    'islemTuruAciklama': kind,
    'dosyaTaraflari': [
      {'adi': 'Ayşe K.', 'rol': 'Davacı'},
    ],
  };

  test('one reader serves both portals, and the same hearing meets', () {
    final fromWeb = parseHearing(row(), web, asked)!;
    final fromMobile = parseHearing(
      row(kind: 'Duruşma', id: 'Zm9v', number: '2025/412 - 1'),
      mobile,
      asked,
    )!;
    expect(fromWeb.key, fromMobile.key);
    expect(fromWeb.at, DateTime(2026, 10, 6, 9, 20));
    final merged = fromWeb.merge(fromMobile);
    expect(merged.kind!.value, 'Ön İnceleme Duruşması');
    expect(merged.ids, {web: '1001', mobile: 'Zm9v'});
  });

  test('a row without a time, number or court is left out', () {
    expect(parseHearing(row(at: ''), web, asked), isNull);
    expect(parseHearing(row(number: ''), web, asked), isNull);
    expect(parseHearing({...row(), 'yerelBirimAd': null}, web, asked), isNull);
  });

  test('the e-hearing link is kept; the judge note is not', () {
    final one = parseHearing(
      {
        ...row(),
        'izinliHakimList': '<b>Hâkim</b>&nbsp;notu',
        'token': 'https://edurusma.example/abc',
      },
      mobile,
      asked,
    )!;
    expect(one.judgeNote, isNull);
    expect(one.isEHearing, isTrue);
  });

  test('the range goes in windows of at most 29 days, ends included', () {
    final windows = hearingWindows(
      DateTime(2026, 9, 6),
      DateTime(2027, 1, 4),
    ).toList();
    for (final (a, b) in windows) {
      expect(b.difference(a).inDays, lessThan(29));
    }
    expect(windows.first.$1, DateTime(2026, 9, 6));
    expect(windows.last.$2, DateTime(2027, 1, 4));
    for (var i = 1; i < windows.length; i++) {
      expect(windows[i].$1, windows[i - 1].$2.add(const Duration(days: 1)));
    }
  });

  test(
    'a failed window makes the answer incomplete and removes nothing',
    () async {
      final db = PortalDatabase.memory();
      addTearDown(db.dispose);
      final now = DateTime(2026, 10, 6);
      var calls = 0;
      var result = await syncHearings(web, db, (a, b) async {
        calls++;
        return a.isAfter(now) || a == DateTime(2026, 9, 6) ? [row()] : [];
      }, now: now);
      expect(result.complete, isTrue);
      expect(calls, greaterThan(3));
      expect(db.hearings(), hasLength(1));

      // The next answer has the hearing's window failing: it stays.
      result = await syncHearings(web, db, (a, b) async {
        if (a.isAfter(now)) throw StateError('ağ hatası');
        return [];
      }, now: now);
      expect(result.complete, isFalse);
      expect(db.hearings(), hasLength(1));

      // A complete answer that lists it at another time moves it.
      result = await syncHearings(web, db, (a, b) async {
        return a == DateTime(2026, 9, 6)
            ? [row(at: '07.10.2026 10:00:00')]
            : [];
      }, now: now);
      expect(result.complete, isTrue);
      expect(db.hearings().single.at, DateTime(2026, 10, 7, 10));
    },
  );

  test('a hearing brings its case, with its id and kind of file', () async {
    final db = PortalDatabase.memory();
    addTearDown(db.dispose);
    await syncHearings(web, db, (a, b) async {
      return a == DateTime(2026, 9, 6)
          ? [
              {
                ...row(),
                'dosyaId': 'w-77',
                'birimId': '1001',
                'dosyaTurKodAciklama': 'Hukuk Dava Dosyası',
              },
            ]
          : [];
    }, now: DateTime(2026, 10, 6));
    final kase = db.cases().values.single;
    expect(kase.ids[web], 'w-77');
    expect(kase.details!.value['dosyaTuru'], 'Hukuk Dava Dosyası');
    expect(kase.details!.value['birimId'], '1001');
  });

  test('a lost session stops asking', () async {
    final db = PortalDatabase.memory();
    addTearDown(db.dispose);
    var calls = 0;
    final result = await syncHearings(web, db, (a, b) async {
      calls++;
      throw StateError('UYAP oturumu sona erdi.');
    }, now: DateTime(2026, 10, 6));
    expect(calls, 1);
    expect(result.complete, isFalse);
  });

  test('a row that cannot be read does not take its hearing off; the rest '
      'still go when UYAP lists them no more', () async {
    final db = PortalDatabase.memory();
    addTearDown(db.dispose);
    final now = DateTime(2026, 10, 6);
    var rows = [
      row(at: '07.10.2026 09:20:00', number: '2025/1', id: '1'),
      row(at: '07.10.2026 10:20:00', number: '2025/2', id: '2'),
      row(at: '07.10.2026 11:20:00', number: '2025/3', id: '3'),
    ];
    Future<void> sync() => syncHearings(
      web,
      db,
      (from, to) async => from.month == 10 && to.day > 6 ? rows : const [],
      now: now,
      daysBefore: 0,
      daysAfter: 20,
    );
    Set<String> kept() => {for (final h in db.hearings()) h.number};
    await sync();
    expect(kept(), {'2025/1', '2025/2', '2025/3'});
    rows = [rows[0], row(at: '', number: '2025/2', id: '2')];
    await sync();
    expect(kept(), {'2025/1', '2025/2'});
    // One that does not say whose it is: nothing is taken off.
    rows = [rows[0], row(at: '', number: '')];
    await sync();
    expect(kept(), {'2025/1', '2025/2'});
  });

  group('hearings further off than three months', () {
    final now = DateTime(2026, 10, 6);
    // Each window's answer: the rows whose day is in it.
    Future<List<Map<String, Object?>>> Function(DateTime, DateTime) list(
      List<Map<String, Object?>> rows, {
      DateTime? refusedFrom,
      void Function()? onAsk,
    }) => (from, to) async {
      onAsk?.call();
      if (refusedFrom != null && !from.isBefore(refusedFrom)) {
        throw StateError('Tarih aralığı geçersiz');
      }
      return [
        for (final r in rows)
          if (parseHearing(r, web, asked)!.at case final at
              when !at.isBefore(from) &&
                  at.isBefore(to.add(const Duration(days: 1))))
            r,
      ];
    };

    test('are read, and go when the list names them no more', () async {
      final db = PortalDatabase.memory();
      addTearDown(db.dispose);
      final near = row(at: '20.10.2026 09:20:00', number: '2025/1', id: '1');
      final may = row(at: '21.05.2027 09:25:00', number: '2025/2', id: '2');
      final june = row(at: '15.06.2027 09:15:00', number: '2025/3', id: '3');
      final first = await syncHearings(
        web,
        db,
        list([near, may, june]),
        now: now,
      );
      expect(first.complete, isTrue);
      expect(first.hearings, 3);
      expect(db.hearings(), hasLength(3));
      await syncHearings(web, db, list([near, june]), now: now);
      expect([for (final h in db.hearings()) h.number], ['2025/1', '2025/3']);
    });

    test('a portal that is not asked so far ahead leaves the near read whole '
        'and is asked once', () async {
      final db = PortalDatabase.memory();
      addTearDown(db.dispose);
      final near = row(at: '20.10.2026 09:20:00', number: '2025/1', id: '1');
      final gone = row(at: '21.10.2026 09:20:00', number: '2025/2', id: '2');
      final far = row(at: '21.05.2027 09:25:00', number: '2025/3', id: '3');
      await syncHearings(web, db, list([near, gone, far]), now: now);
      var asks = 0;
      final result = await syncHearings(
        web,
        db,
        list([near], refusedFrom: DateTime(2027, 1, 5), onAsk: () => asks++),
        now: now,
      );
      expect(result.complete, isTrue);
      expect(
        asks,
        hearingWindows(DateTime(2026, 9, 6), DateTime(2027, 1, 4)).length + 1,
      );
      // The near one is off; the far one, not read, stays.
      expect([for (final h in db.hearings()) h.number], ['2025/1', '2025/3']);
    });

    test('one whose day was changed is remembered', () async {
      final db = PortalDatabase.memory();
      addTearDown(db.dispose);
      final day = DateTime.now().add(const Duration(days: 20));
      String at(DateTime d) =>
          '${'${d.day}'.padLeft(2, '0')}.${'${d.month}'.padLeft(2, '0')}'
          '.${d.year} 09:20:00';
      await syncHearings(web, db, list([row(at: at(day))]));
      expect(db.goneHearings(), isEmpty);
      final later = day.add(const Duration(days: 150));
      await syncHearings(
        web,
        db,
        list([row(at: at(later)), row(at: at(day), number: '2025/9', id: '9')]),
      );
      final gone = db.goneHearings().single;
      expect(gone.at, DateTime(day.year, day.month, day.day, 9, 20));
      expect(db.hearings(caseKey: gone.caseKey), hasLength(1));
    });
  });
}
