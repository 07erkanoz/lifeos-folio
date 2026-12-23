import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';

import 'package:evrak_convert/services/live/live_remote.dart';
import 'package:evrak_convert/services/live/live_share.dart';
import 'package:evrak_convert/services/office/office_chat.dart';
import 'package:evrak_convert/services/office/office_identity.dart';
import 'package:evrak_convert/services/office/office_known.dart';
import 'package:evrak_convert/services/office/office_ledger.dart';
import 'package:evrak_convert/services/office/office_network.dart';
import 'package:evrak_convert/services/office/office_pairing.dart';
import 'package:evrak_convert/services/office/office_peer.dart';
import 'package:evrak_convert/services/office/office_task.dart';
import 'package:evrak_convert/services/office/task_package.dart';
import 'package:evrak_convert/services/security/secret_store.dart';
import 'package:evrak_convert/services/sync/own_remote.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/canli_relay/relay.dart';
import 'support/clear.dart';

class _Store extends SecretStore {
  final kept = <String, Map<String, Object?>>{};
  @override
  Future<bool> write(String name, Map<String, Object?> value) async {
    kept[name] = value;
    return true;
  }

  @override
  Future<Map<String, Object?>?> read(String name) async => kept[name];
}

// Senkron between the person's own devices on different networks: they
// meet in a room of the relay, prove themselves with their device keys as
// on the network, and are kept alike; the relay carries what it cannot
// open and stops at the person's quota.
void main() {
  late Directory dir;
  late RelayServer relay;
  final server = LiveRelay.server;

  setUp(() async {
    HttpOverrides.global = null;
    dir = Directory.systemTemp.createTempSync('folio_uzak_senkron_');
  });
  tearDown(() async {
    await relay.close();
    LiveRelay.server = server;
    await clear(dir);
  });

  Future<void> until(bool Function() done, [String? what]) async {
    for (var i = 0; i < 1500 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue, reason: what);
  }

  Future<OfficeNetwork> folio(String device) async {
    File f(String n) => File('${dir.path}/$device/$n');
    final net = OfficeNetwork(
      settings: () async => f('buro.json'),
      known: KnownDevices(file: () async => f('k.json')),
      ledger: OfficeLedger(file: () async => f('d.json')),
      tasks: OfficeTasks(file: () async => f('g.json')),
      chats: OfficeChats(file: () async => f('m.json')),
      packages: TaskPackages(file: () async => f('p.json')),
    );
    final identity = await OfficeIdentity.load(store: _Store());
    await net.listenForTesting(
      identity,
      OfficePeer(
        deviceId: identity.deviceId,
        userId: identity.userId,
        name: 'Av. Deniz Yılmaz',
        device: device,
        platform: OfficePlatform.linux,
      ),
    );
    return net;
  }

  /// A computer and a phone of one person, known to each other (as once
  /// on the office's network).
  Future<(OfficeNetwork, OfficeNetwork)> ownPair() async {
    final pc = await folio('bilgisayar'), phone = await folio('telefon');
    pc.seenForTesting(phone.self!);
    phone.seenForTesting(pc.self!);
    final asking = pc.pair(phone.self!)!;
    await until(
      () => phone.incoming.value?.code != null && asking.code != null,
    );
    phone.incoming.value!.confirm();
    asking.confirm();
    await until(() => asking.keyed != null);
    await until(() => pc.self!.userId == phone.self!.userId);
    return (pc, phone);
  }

  /// The room [waiter] waits in for [comer]: named by either alike.
  Future<String> roomOf(OfficeNetwork waiter, OfficeNetwork comer) async =>
      (await comer.ownTag(
        'oda|${waiter.self!.deviceId}|${comer.self!.deviceId}',
      ))!;

  Future<RelayWire> meet(
    OfficeNetwork waiter,
    OfficeNetwork comer, {
    required String person,
    Completer<bool>? answered,
  }) async {
    final room = await roomOf(waiter, comer);
    final waiting = await RelayWire.connect(room, 'paylasan', person: person);
    final coming = await RelayWire.connect(room, 'katilan', person: person);
    expect((await waiting.next(const Duration(seconds: 5)))?['t'], 'katilan');
    unawaited(
      waiter.answerOwnOver(waiting, comer.self!.deviceId).then((ok) {
        answered?.complete(ok);
      }),
    );
    return coming;
  }

  test('two own devices on different networks are kept alike over the '
      'relay, proving themselves as on the network', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (pc, phone) = await ownPair();
    final kept = <String, Object?>{};
    pc.ownParts['ajanda'] = OwnPart(
      export: () async => {'kimden': 'bilgisayar'},
      merge: (theirs) async {
        kept['bilgisayar'] = theirs;
        return true;
      },
    );
    phone.ownParts['ajanda'] = OwnPart(
      export: () async => {'kimden': 'telefon'},
      merge: (theirs) async {
        kept['telefon'] = theirs;
        return true;
      },
    );
    // The person's tags, made with their private key: alike on their own
    // devices, unlike anyone else's.
    final person = (await pc.ownTag('kota'))!;
    expect(person, await phone.ownTag('kota'));
    expect(person, hasLength(43));
    expect(
      await pc.ownTag('oda|${pc.self!.deviceId}|${phone.self!.deviceId}'),
      await roomOf(pc, phone),
    );
    final stranger = await folio('yabanci');
    expect(await stranger.ownTag('kota'), isNot(person));
    final answered = Completer<bool>();
    final coming = await meet(pc, phone, person: person, answered: answered);
    expect(await phone.syncOwnOver(coming, pc.self!.deviceId), isTrue);
    expect(await answered.future, isTrue);
    await until(() => kept['bilgisayar'] != null);
    expect(kept['telefon'], {'kimden': 'bilgisayar'});
    expect(kept['bilgisayar'], {'kimden': 'telefon'});
    expect(phone.synced.containsKey(pc.self!.deviceId), isTrue);
  });

  test('a device that is not the person\'s is not let in, though it '
      'finds the room', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (pc, phone) = await ownPair();
    final stranger = await folio('yabanci');
    var given = false;
    pc.ownParts['ajanda'] = OwnPart(
      export: () async {
        given = true;
        return {'gizli': true};
      },
      merge: (_) async => false,
    );
    stranger.ownParts['ajanda'] = OwnPart(
      export: () async => const {},
      merge: (_) async => true,
    );
    final person = (await pc.ownTag('kota'))!;
    final room = await roomOf(pc, phone);
    final waiting = await RelayWire.connect(room, 'paylasan', person: person);
    final coming = await RelayWire.connect(room, 'katilan', person: person);
    await waiting.next(const Duration(seconds: 5));
    final answered = pc.answerOwnOver(waiting, phone.self!.deviceId);
    // Not the device the room is for: turned away, whatever it is.
    expect(await stranger.syncOwnOver(coming, pc.self!.deviceId), isFalse);
    expect(await answered, isFalse);
    expect(given, isFalse);
  });

  test('the person quota: past it the room is closed and the door '
      'says so', () async {
    relay = await RelayServer.start(limits: const RelayLimits(personDay: 3000));
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (pc, phone) = await ownPair();
    for (final net in [pc, phone]) {
      net.ownParts['ajanda'] = OwnPart(
        // What does not pack small: random bytes.
        export: () async => {
          'veri': base64Encode(
            List.generate(20000, (_) => Random.secure().nextInt(256)),
          ),
        },
        merge: (_) async => true,
      );
    }
    final person = (await pc.ownTag('kota'))!;
    final coming = await meet(pc, phone, person: person);
    expect(await phone.syncOwnOver(coming, pc.self!.deviceId), isFalse);
    expect(coming.closeCode, 4429);
    // The next try is turned away at the door, as a quota (429).
    await expectLater(
      RelayWire.connect(await roomOf(pc, phone), 'paylasan', person: person),
      throwsA(predicate((e) => '$e'.contains('429'))),
    );
  });

  test('a word held for whoever listens next: one that takes the first '
      'and stops leaves the second', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final room = 'a' * 43;
    final waiting = await RelayWire.connect(room, 'paylasan');
    final coming = await RelayWire.connect(room, 'katilan');
    await waiting.next(const Duration(seconds: 5));
    coming
      ..send({'n': 1})
      ..send({'n': 2});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect((await waiting.messages.first)['n'], 1);
    expect((await waiting.messages.first)['n'], 2);
    await waiting.close();
    await coming.close();
  });

  test('an address\'s day counts in every room, live documents\' too; '
      'the relay full is told apart from a quota', () async {
    relay = await RelayServer.start(
      limits: const RelayLimits(addressDay: 1000, perAddress: 2),
    );
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final room = 'b' * 43;
    final waiting = await RelayWire.connect(room, 'paylasan');
    final coming = await RelayWire.connect(room, 'katilan');
    await waiting.next(const Duration(seconds: 5));
    // Two sockets from this address: a third is the relay full (503).
    await expectLater(
      RelayWire.connect('c' * 43, 'paylasan'),
      throwsA(predicate((e) => '$e'.contains('503'))),
    );
    coming.send({'veri': 'x' * 2000});
    await coming.done;
    expect(coming.closeCode, 4429);
    await waiting.close();
    await expectLater(
      RelayWire.connect('d' * 43, 'paylasan'),
      throwsA(predicate((e) => '$e'.contains('429'))),
    );
  });

  test('an address brings ten new tags a day; one seen this month is let '
      'in still', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    String tag(int i) => '$i'.padLeft(43, 'k');
    final open = <RelayWire>[];
    for (var i = 0; i < 10; i++) {
      final w = await RelayWire.connect(tag(i) * 1, 'paylasan', person: tag(i));
      open.add(w);
      await w.close();
    }
    await expectLater(
      RelayWire.connect('e' * 43, 'paylasan', person: tag(10)),
      throwsA(predicate((e) => '$e'.contains('429'))),
    );
    final again = await RelayWire.connect('f' * 43, 'paylasan', person: tag(3));
    expect(again.closed, isFalse);
    await again.close();
  });

  test('a document sent to an own device elsewhere goes over the relay, '
      'ten megabytes at most; a light question is answered, a bulky one '
      'is not', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (pc, phone) = await ownPair();
    final inbox = Directory('${dir.path}/gelen')..createSync();
    pc.inbox = () async => inbox;
    pc.ownAnswers['oturum-ver'] = (asked) async => ({'oturum': 'var'}, null);
    pc.ownAnswers['uyap-evrak'] = (asked) async => ({'evrak': 'cok'}, null);
    for (final net in [pc, phone]) {
      net.ownParts['ajanda'] = OwnPart(
        export: () async => const {},
        merge: (_) async => false,
      );
    }
    final person = (await phone.ownTag('kota'))!;
    // The pc waits for the phone; the phone reaches it through its hook.
    Future<RelayWire> waitOnce() async {
      final w = await RelayWire.connect(
        await roomOf(pc, phone),
        'paylasan',
        person: person,
      );
      unawaited(() async {
        await w.next(const Duration(seconds: 10));
        await pc.answerOwnOver(w, phone.self!.deviceId);
      }());
      return w;
    }

    phone.ownRelay = (id) async {
      await waitOnce();
      return RelayWire.connect(
        await roomOf(pc, phone),
        'katilan',
        person: person,
      );
    };
    // Not on one network: the phone's network does not see the pc.
    phone.lostForTesting(pc.self!.deviceId);
    final paper = File('${dir.path}/dilekce.udf')
      ..writeAsBytesSync(List.filled(2048, 7));
    expect(await phone.sendOwnRemote(pc.self!.deviceId, [paper.path]), isNull);
    await until(() => File('${inbox.path}/dilekce.udf').existsSync());
    await until(() => File('${inbox.path}/dilekce.udf').lengthSync() == 2048);
    final big = File('${dir.path}/arsiv.pdf')
      ..writeAsBytesSync(List.filled(11 * 1024 * 1024, 1));
    expect(
      await phone.sendOwnRemote(pc.self!.deviceId, [big.path]),
      contains('10 MB'),
    );
    // The document's talk over: its room let go of.
    await until(() => relay.rooms == 0);
    expect(
      (await phone.askOwn(pc.self!.deviceId, 'oturum-ver'))?['oturum'],
      'var',
    );
    // UYAP's documents in bulk wait for one network.
    expect(await phone.askOwn(pc.self!.deviceId, 'uyap-evrak'), isNull);
  });

  test('through OwnRemote itself: each waits for the other, a document of '
      'many pieces comes whole, and the room is waited in again', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (pc, phone) = await ownPair();
    final inbox = Directory('${dir.path}/gelen2')..createSync();
    pc.inbox = () async => inbox;
    for (final net in [pc, phone]) {
      net.ownParts['ajanda'] = OwnPart(
        export: () async => const {},
        merge: (_) async => false,
      );
    }
    // On different networks.
    pc.lostForTesting(phone.self!.deviceId);
    phone.lostForTesting(pc.self!.deviceId);
    final pcRemote = OwnRemote(network: pc, every: const Duration(hours: 1));
    final phoneRemote = OwnRemote(
      network: phone,
      every: const Duration(hours: 1),
    );
    addTearDown(pcRemote.stop);
    addTearDown(phoneRemote.stop);
    pcRemote.start();
    phoneRemote.start();
    // Both rooms open (each waits for the other), and the first keeping
    // alike done by the one whose id sorts last.
    await until(() => relay.rooms >= 1);
    final bytes = List.generate(300 * 1024, (i) => i % 251);
    final paper = File('${dir.path}/tarama.pdf')..writeAsBytesSync(bytes);
    expect(await phone.sendOwnRemote(pc.self!.deviceId, [paper.path]), isNull);
    final came = File('${inbox.path}/tarama.pdf');
    await until(() => came.existsSync() && came.lengthSync() == bytes.length);
    expect(came.readAsBytesSync(), bytes);
    // The pc's room for the phone waited in again at once: a second
    // document, right after, comes too.
    final second = File('${dir.path}/ek.udf')..writeAsBytesSync([1, 2, 3]);
    expect(await phone.sendOwnRemote(pc.self!.deviceId, [second.path]), isNull);
    final came2 = File('${inbox.path}/ek.udf');
    await until(() => came2.existsSync() && came2.lengthSync() == 3);
  });

  test('ten megabytes counted without wrapping round', () {
    Map<String, Object?> offer(List<Object?> sizes) => {
      't': 'offer',
      'files': [
        for (final s in sizes) {'n': 'a.pdf', 's': s, 'h': 'x'},
      ],
    };
    expect(OfficeNetwork.lightOffer(offer([1024, 2048])), isTrue);
    expect(OfficeNetwork.lightOffer(offer([11 * 1024 * 1024])), isFalse);
    // Two of the largest would add to -2.
    expect(
      OfficeNetwork.lightOffer(
        offer([9223372036854775807, 9223372036854775807]),
      ),
      isFalse,
    );
    expect(OfficeNetwork.lightOffer(offer([1.5])), isFalse);
    expect(
      OfficeNetwork.lightOffer({
        ...offer([10]),
        'meta': {'senkron': 'klasor'},
      }),
      isFalse,
    );
  });

  test('a device on another network is known by a code typed there, and '
      'takes the person\'s key over the relay, sealed', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final home = await folio('ev'), office = await folio('ofis');
    expect(home.self!.userId, isNot(office.self!.userId));
    final invite = (await home.inviteRemote())!;
    expect(QrInvite.normalCode(invite.code!), invite.code);
    // Typed as people type: small letters, no dashes, O for 0.
    final typed = invite.code!.toLowerCase().replaceAll('-', ' ');
    expect(QrInvite.normalCode(typed), invite.code);
    // A code no device waits for finds no one.
    expect(await office.pairByCode(QrInvite.newCode()), isNull);
    await until(() => relay.rooms == 1, 'oda');
    final asking = (await office.pairByCode(typed))!;
    await until(() => asking.state == PairingState.done);
    expect(asking.byQr, isTrue);
    await until(() => home.self!.userId == office.self!.userId);
    // Told only once the key was kept on the other side.
    await until(() => asking.keyed != null);
    expect(asking.keyed, isTrue);
    expect(home.isKnown(office.self!.deviceId), isTrue);
    expect(office.isKnown(home.self!.deviceId), isTrue);
    expect(home.ownKnown.single.deviceId, office.self!.deviceId);
    await until(() => office.ownKnown.length == 1);
    // A code is for one device: gone once used.
    expect(home.remoteInvite.value, isNull);
    await until(() => relay.rooms == 0);
  });

  test('a code made elsewhere is not passed for by a device that only '
      'waits in its room', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final office = await folio('ofis');
    final code = QrInvite.newCode();
    // Someone waits in the code's room without knowing the code itself.
    final fake = await RelayWire.connect(QrInvite.roomOf(code), 'paylasan');
    unawaited(() async {
      final came = await fake.next(const Duration(seconds: 5));
      expect(came?['t'], 'katilan');
      final pair = await fake.next(const Duration(seconds: 5));
      final other = OfficeIdentity.load(store: _Store());
      final id = await other;
      fake.send({
        't': 'pair-ok',
        'v': OfficePeer.protocol,
        'id': id.deviceId,
        'dk': base64Encode(id.devicePublic.bytes),
        'u': id.userId,
        'n': 'Av. Deniz Yılmaz',
        'c': 'sahte',
        'p': 'linux',
        'nonce': base64Encode(List.filled(32, 1)),
        'davetcevap': base64Encode(List.filled(32, 2)),
        'got': pair?['t'],
      });
    }());
    final asking = (await office.pairByCode(code))!;
    await until(() => asking.finished);
    expect(asking.state, PairingState.failed);
    expect(office.ownKnown, isEmpty);
    await fake.close();
  });

  test('two own devices that never met learn of each other from a third, '
      'and one forgotten is not brought back', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (office, phone) = await ownPair();
    final home = await folio('ev');
    // The phone, away from the office, types the home computer's code.
    final invite = (await home.inviteRemote())!;
    await until(() => relay.rooms == 1, 'oda');
    final asking = (await phone.pairByCode(invite.code!))!;
    await until(() => asking.state == PairingState.done, 'eşleşme');
    // The key gone over and taken: only then is home the phone's own.
    await until(() => asking.keyed != null, 'anahtar aktarımı');
    expect(asking.keyed, isTrue);
    expect(home.self!.userId, office.self!.userId);
    expect(office.isKnown(home.self!.deviceId), isFalse);
    // The phone and the office keep alike: the office learns of home.
    final person = (await office.ownTag('kota'))!;
    Future<void> talk() async {
      final answered = Completer<bool>();
      final coming = await meet(
        office,
        phone,
        person: person,
        answered: answered,
      );
      expect(await phone.syncOwnOver(coming, office.self!.deviceId), isTrue);
      expect(await answered.future, isTrue);
    }

    await talk();
    await until(() => office.isKnown(home.self!.deviceId), 'rehber');
    final learned = office.ownKnown.singleWhere(
      (d) => d.deviceId == home.self!.deviceId,
    );
    expect(learned.device, 'ev');
    expect(learned.userId, office.self!.userId);
    // Forgotten at the office, the phone's list does not bring it back.
    await office.forget(home.self!.deviceId);
    await talk();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(office.isKnown(home.self!.deviceId), isFalse);
  });

  test('a device known by a code, its rooms waited in from before, sends '
      'a document to the office over the relay', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (office, phone) = await ownPair();
    final home = await folio('ev');
    final inbox = Directory('${dir.path}/gelen3')..createSync();
    office.inbox = () async => inbox;
    for (final net in [office, phone, home]) {
      net.ownParts['ajanda'] = OwnPart(
        export: () async => const {},
        merge: (_) async => false,
      );
    }
    office.lostForTesting(phone.self!.deviceId);
    phone.lostForTesting(office.self!.deviceId);
    final oR = OwnRemote(network: office, every: const Duration(seconds: 2));
    final hR = OwnRemote(network: home, every: const Duration(seconds: 2));
    addTearDown(oR.stop);
    addTearDown(hR.stop);
    oR.start();
    hR.start();
    final invite = (await home.inviteRemote())!;
    await until(
      () => home.remoteInvite.value != null && relay.rooms >= 1,
      'oda',
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final asking = (await office.pairByCode(invite.code!))!;
    await until(() => asking.keyed != null, 'anahtar');
    expect(asking.keyed, isTrue);
    await Future<void>.delayed(const Duration(seconds: 6));
    // Questions asked of the office over and over, as at a first keeping
    // alike of UYAP's records: a document sent meanwhile waits its turn.
    office.ownAnswers['uyap-is'] = (asked) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return (<String, Object?>{'ok': true}, null);
    };
    var asking2 = true;
    var answered = 0;
    final questions = () async {
      while (asking2) {
        if (await home.askOwn(office.self!.deviceId, 'uyap-is') != null) {
          answered++;
        }
      }
    }();
    await until(() => answered >= 1, 'soru');
    final paper = File('${dir.path}/belge.pdf')..writeAsBytesSync([1, 2, 3, 4]);
    expect(
      await home.sendOwnRemote(office.self!.deviceId, [paper.path]),
      isNull,
    );
    final came = File('${inbox.path}/belge.pdf');
    await until(() => came.existsSync() && came.lengthSync() == 4, 'geldi');
    asking2 = false;
    await questions;
    expect(answered, greaterThan(1));
    // Each case's list of documents is not given unpacked over the relay,
    // as an older Folio asks. Packed it is, and the cases themselves.
    office.ownAnswers['uyap-al'] = (asked) async =>
        (<String, Object?>{'parca': asked['parca']}, null);
    expect(
      await home.askOwn(
        office.self!.deviceId,
        'uyap-al',
        body: {'parca': 'kayitlar', 'anahtarlar': <String>[]},
      ),
      isNull,
    );
    expect(
      (await home.askOwn(
        office.self!.deviceId,
        'uyap-al',
        body: {'parca': 'davalar', 'anahtarlar': <String>[]},
      ))?['parca'],
      'davalar',
    );
    expect(
      (await home.askOwn(
        office.self!.deviceId,
        'uyap-al',
        body: {'parca': 'kayit-paket', 'anahtarlar': <String>[]},
      ))?['parca'],
      'kayit-paket',
    );
  });

  test('a document is shown live on one of the person\'s own devices on '
      'another network, over the relay, change by change', () async {
    relay = await RelayServer.start();
    LiveRelay.server = Uri.parse('ws://127.0.0.1:${relay.port}');
    final (office, phone) = await ownPair();
    final home = await folio('ev');
    for (final net in [office, phone, home]) {
      net.ownParts['ajanda'] = OwnPart(
        export: () async => const {},
        merge: (_) async => false,
      );
    }
    office.lostForTesting(phone.self!.deviceId);
    phone.lostForTesting(office.self!.deviceId);
    final oR = OwnRemote(network: office, every: const Duration(seconds: 2));
    final hR = OwnRemote(network: home, every: const Duration(seconds: 2));
    addTearDown(oR.stop);
    addTearDown(hR.stop);
    oR.start();
    hR.start();
    final invite = (await home.inviteRemote())!;
    await until(
      () => home.remoteInvite.value != null && relay.rooms >= 1,
      'oda',
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final asking = (await office.pairByCode(invite.code!))!;
    await until(() => asking.keyed != null, 'anahtar');
    expect(asking.keyed, isTrue);
    await Future<void>.delayed(const Duration(seconds: 6));

    // Shown from home to the office, not on its network.
    LiveShare.instance.listen(office);
    var text = 'Merhaba\n';
    final host = LiveShareHost(
      title: 'Acil dilekçe',
      snapshot: () =>
          (delta: (Delta()..insert(text)).toJson(), blocks: const []),
      blockCount: () => 0,
      network: home,
    );
    addTearDown(host.close);
    expect(await host.invite(office.self!.deviceId, 'ofis'), isTrue);
    await until(
      () => LiveShare.instance.incoming.value.isNotEmpty,
      'davet geldi',
    );
    final session = LiveShare.instance.incoming.value.single;
    expect(session.title, 'Acil dilekçe');
    session.accept();
    await until(() => session.ready, 'belge açıldı');
    await until(
      () => host.peers.value.single.state == LivePeerState.watching,
      'izliyor',
    );
    var got = 0;
    session.changes.listen((_) => got++);
    host.body(
      Delta()
        ..retain(7)
        ..insert(' ofis'),
    );
    text = 'Merhaba ofis\n';
    await until(() => got >= 1, 'değişiklik geldi');
    expect(session.document!.toPlainText(), 'Merhaba ofis\n');
  });
}
