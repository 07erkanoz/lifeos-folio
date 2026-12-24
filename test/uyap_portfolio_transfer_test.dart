import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:evrak_convert/services/office/office_link.dart';
import 'package:evrak_convert/services/portal/portal_channel.dart';
import 'package:evrak_convert/services/portal/portal_hearing.dart';
import 'package:evrak_convert/services/portal/portal_database.dart';
import 'package:evrak_convert/services/sync/uyap_own_sync.dart';
import 'package:evrak_convert/services/uyap/uyap_case_store.dart';
import 'package:evrak_convert/services/uyap/uyap_web_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/clear.dart';

/// The cases' lists of documents from one own device to another: a case
/// too large for one message, one that cannot be given, a device gone
/// halfway, and a Folio from before the lists went packed.
void main() {
  const court = 'Manavgat 1. İcra Dairesi';
  late Directory dir;
  late UyapCaseStore pc, phone;
  late PortalDatabase pcDb, phoneDb;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('folio_portfoy_');
    pc = UyapCaseStore(directory: Directory('${dir.path}/pc'));
    phone = UyapCaseStore(directory: Directory('${dir.path}/telefon'));
    pcDb = PortalDatabase.memory();
    phoneDb = PortalDatabase.memory();
  });
  tearDown(() {
    pcDb.dispose();
    phoneDb.dispose();
    return clear(dir);
  });

  final random = Random(7);
  String noise(int length) => String.fromCharCodes([
    for (var i = 0; i < length; i++) 0x21 + random.nextInt(0x5d),
  ]);

  /// Case [n] kept on the computer with [documents] documents, each
  /// described in [words].
  Future<void> keep(int n, {int documents = 1, String Function()? words}) =>
      pc.keep(
        target: UyapCase('x$n', '2026/$n', 'i7', court),
        details: const UyapCaseDetails(),
        parties: const [UyapParty('A', 'Alacaklı', '', '')],
        documents: UyapCaseDocuments([
          for (var i = 0; i < documents; i++)
            UyapCaseDocument(
              key: 'e$n-$i',
              documentId: '',
              caseId: '',
              type: 'Dilekçe',
              number: '$i',
              approved: '01/12/2026 09:00',
              sender: court,
              description: words?.call() ?? 'evrak',
            ),
        ]),
        now: DateTime(2026, 12, 1).add(Duration(hours: n)),
      );

  /// As the network carries an answer: nothing past a line of
  /// [OfficeLink.maxLine] once sealed and in base64.
  Map<String, Object?>? carried(Map<String, Object?> answer) {
    final line = jsonEncode(answer);
    return utf8.encode(line).length * 4 ~/ 3 > OfficeLink.maxLine
        ? null
        : jsonDecode(line) as Map<String, Object?>;
  }

  Future<Set<String>> onPhone() async => {
    for (final (r, _) in await phone.cases(counted: false)) r.number,
  };

  test('a case too large for one message comes, and those after it', () async {
    for (var n = 1; n <= 12; n++) {
      await keep(n);
    }
    // Large however it is packed, and large but alike all through.
    await keep(13, documents: 300, words: () => noise(8000));
    await keep(14, documents: 9000, words: () => 'Tebligat mazbatası ' * 20);
    var asks = 0;
    final a = UyapOwnSync(
      database: () async => pcDb,
      store: pc,
      ask: (_, _) async => null,
    );
    final b = UyapOwnSync(
      database: () async => phoneDb,
      store: phone,
      ask: (_, body) async {
        asks++;
        return carried(await a.answer(body));
      },
    );
    pcDb.setMeta('portfolio_at', DateTime(2026, 12, 20).toIso8601String());
    expect(await b.merge(await a.summary('pc')), isTrue);
    expect(await onPhone(), {for (var n = 1; n <= 14; n++) '2026/$n'});
    final large = (await phone.load(court, '2026/13'))!;
    expect(large.documents, hasLength(300));
    expect(
      large.documents.last.description,
      (await pc.load(court, '2026/13'))!.documents.last.description,
    );
    expect(phoneDb.meta('portfolio_at'), isNotNull, reason: 'all of it came');
    // Alike now: nothing is asked again.
    asks = 0;
    await b.merge(await a.summary('pc'));
    expect(asks, 0);
  });

  test('gone halfway: what came stays, the rest comes next time', () async {
    for (var n = 1; n <= 16; n++) {
      await keep(n, documents: 40, words: () => noise(8000));
    }
    final a = UyapOwnSync(
      database: () async => pcDb,
      store: pc,
      ask: (_, _) async => null,
    );
    // Enough for the first pack, not for all of them.
    var left = 9;
    final b = UyapOwnSync(
      database: () async => phoneDb,
      store: phone,
      ask: (_, body) async => left-- > 0 ? carried(await a.answer(body)) : null,
    );
    pcDb.setMeta('portfolio_at', DateTime(2026, 12, 20).toIso8601String());
    await b.merge(await a.summary('pc'));
    expect((await onPhone()).length, inInclusiveRange(1, 15));
    expect(phoneDb.meta('portfolio_at'), isNull);
    left = 1000;
    await b.merge(await a.summary('pc'));
    expect(await onPhone(), hasLength(16));
    expect(phoneDb.meta('portfolio_at'), isNotNull);
  });

  test(
    'from a Folio of before: one it cannot give holds back no other',
    () async {
      for (var n = 1; n <= 9; n++) {
        if (n != 7) await keep(n);
      }
      await keep(7, documents: 300, words: () => noise(8000));
      final a = UyapOwnSync(
        database: () async => pcDb,
        store: pc,
        ask: (_, _) async => null,
      );
      final b = UyapOwnSync(
        database: () async => phoneDb,
        store: phone,
        ask: (_, body) async => body['parca'] == 'kayit-paket'
            ? const {}
            : carried(await a.answer(body)),
      );
      await b.merge(await a.summary('pc'));
      expect(await onPhone(), {
        for (var n = 1; n <= 9; n++)
          if (n != 7) '2026/$n',
      });
    },
  );

  test('to a Folio of before: the large ones are named last', () async {
    await keep(1);
    await keep(2, documents: 500);
    await keep(3);
    final a = UyapOwnSync(
      database: () async => pcDb,
      store: pc,
      ask: (_, _) async => null,
    );
    final named = (await a.summary('pc'))['kayitlar'] as Map;
    expect(named.keys.last, (await pc.load(court, '2026/2'))!.key);
  });

  test('hearings a year ahead go too, and an older Folio that gives three '
      'months alone takes none of them off', () async {
    final now = DateTime.now();
    PortalHearing at(int days, String number) => PortalHearing.create(
      number: number,
      court: court,
      at: DateTime(now.year, now.month, now.day + days, 9),
    );
    void keepHearings(PortalDatabase db, List<PortalHearing> list) =>
        db.mergeHearings(
          PortalChannel.uyapMobile,
          now,
          now,
          list,
          complete: false,
        );
    keepHearings(pcDb, [at(10, '2026/1'), at(200, '2026/2')]);
    keepHearings(phoneDb, [at(11, '2026/3'), at(210, '2026/4')]);
    for (final k in ['hearings_at:uyapWeb', 'hearings_far_at:uyapWeb']) {
      pcDb.setMeta(k, now.toIso8601String());
    }
    final a = UyapOwnSync(
      database: () async => pcDb,
      store: pc,
      ask: (_, _) async => null,
    );
    final b = UyapOwnSync(
      database: () async => phoneDb,
      store: phone,
      ask: (_, body) async => carried(await a.answer(body)),
    );
    Set<String> kept() => {for (final h in phoneDb.hearings()) h.number};
    final older = await a.summary('pc')
      ..remove('durusmalarUzak');
    (older['damga'] as Map).remove('hearings_far_at:uyapWeb');
    await b.merge(older);
    expect(kept(), {'2026/1', '2026/4'});
    await b.merge(await a.summary('pc'));
    expect(kept(), {'2026/1', '2026/2'});
    expect(await b.merge(await a.summary('pc')), isFalse);
  });

  test('the last day of the three months goes whole without the later ones, '
      'and is taken off, but not for an older Folio\'s list', () async {
    final now = DateTime.now();
    final late = PortalHearing.create(
      number: '2026/1',
      court: court,
      at: DateTime(now.year, now.month, now.day + 90, 23, 59),
    );
    final other = PortalHearing.create(
      number: '2026/2',
      court: court,
      at: DateTime(now.year, now.month, now.day + 10, 9),
    );
    pcDb.mergeHearings(PortalChannel.uyapMobile, now, now, [
      late,
      other,
    ], complete: false);
    // The later ones could not be read: no time of theirs.
    pcDb.setMeta('hearings_at:uyapWeb', now.toIso8601String());
    final a = UyapOwnSync(
      database: () async => pcDb,
      store: pc,
      ask: (_, _) async => null,
    );
    var cut = false;
    final b = UyapOwnSync(
      database: () async => phoneDb,
      store: phone,
      ask: (_, body) async {
        final answer = carried(await a.answer(body));
        if (cut) {
          (answer!['durusmalar'] as List).removeWhere(
            (h) => (h as Map)['key'] == late.key,
          );
        }
        return answer;
      },
    );
    Set<String> kept() => {for (final h in phoneDb.hearings()) h.number};
    await b.merge(await a.summary('pc'));
    expect(kept(), {'2026/1', '2026/2'});
    cut = true;
    pcDb.setMeta(
      'hearings_at:uyapWeb',
      now.add(const Duration(seconds: 1)).toIso8601String(),
    );
    Future<Map<String, Object?>> without() async => await a.summary('pc')
      ..['durusmalar'] = 'eski';
    // One from before ends its list at the hour: it says nothing of it.
    await b.merge(
      await without()
        ..remove('durusmalarUzak'),
    );
    expect(kept(), {'2026/1', '2026/2'});
    // One of today gives that day whole: cancelled there, it goes here.
    pcDb.setMeta(
      'hearings_at:uyapWeb',
      now.add(const Duration(seconds: 2)).toIso8601String(),
    );
    await b.merge(await without());
    expect(kept(), {'2026/2'});
  });
}
