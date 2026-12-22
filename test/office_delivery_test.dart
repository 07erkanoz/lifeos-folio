import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:evrak_convert/services/office/office_chat.dart';
import 'package:evrak_convert/services/office/office_identity.dart';
import 'package:evrak_convert/services/office/office_known.dart';
import 'package:evrak_convert/services/office/office_ledger.dart';
import 'package:evrak_convert/services/office/office_link.dart';
import 'package:evrak_convert/services/office/office_network.dart';
import 'package:evrak_convert/services/office/office_peer.dart';
import 'package:evrak_convert/services/office/office_task.dart';
import 'package:evrak_convert/services/office/office_transfer.dart';
import 'package:evrak_convert/services/office/task_package.dart';
import 'package:evrak_convert/services/security/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/clear.dart';

/// Known devices kept on a disk that is slow for the device [slow] names.
class _Known extends KnownDevices {
  _Known({required Future<File> Function() file})
    : _at = file,
      super(file: file);
  final Future<File> Function() _at;
  static String? slow;

  @override
  Future<void> remember(KnownDevice device) async {
    final slow = _Known.slow;
    if (slow != null && (await _at()).path.contains(slow)) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    await super.remember(device);
  }
}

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

// What was written while the other could not be reached goes later, once,
// and nothing is said to have reached that did not.
void main() {
  late Directory dir;
  late OfficeNetwork a, b;

  Future<OfficeNetwork> folio(String name, String device) async {
    final net = OfficeNetwork(
      settings: () async => File('${dir.path}/$device/buro.json'),
      known: _Known(file: () async => File('${dir.path}/$device/k.json')),
      ledger: OfficeLedger(
        file: () async => File('${dir.path}/$device/d.json'),
      ),
      tasks: OfficeTasks(file: () async => File('${dir.path}/$device/g.json')),
      chats: OfficeChats(file: () async => File('${dir.path}/$device/m.json')),
      packages: TaskPackages(
        file: () async => File('${dir.path}/$device/p.json'),
      ),
    );
    Directory('${dir.path}/$device/gelen').createSync(recursive: true);
    net.inbox = () async => Directory('${dir.path}/$device/gelen');
    final identity = await OfficeIdentity.load(store: _Store());
    await net.listenForTesting(
      identity,
      OfficePeer(
        deviceId: identity.deviceId,
        userId: identity.userId,
        name: name,
        device: device,
        platform: OfficePlatform.linux,
      ),
    );
    return net;
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 1500 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  File file(String name, int size, {int seed = 1}) {
    final r = Random(seed);
    return File('${dir.path}/$name')
      ..writeAsBytesSync([for (var i = 0; i < size; i++) r.nextInt(256)]);
  }

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('folio_send_');
    a = await folio('Av. Deniz Kaya', 'deniz-pc');
    b = await folio('Av. Mert Yıldız', 'mert-pc');
    final asking = a.pair(b.self!)!;
    await until(() => b.incoming.value?.code != null);
    b.incoming.value!.confirm();
    asking.confirm();
    await until(
      () => a.isKnown(b.self!.deviceId) && b.isKnown(a.self!.deviceId),
    );
    a.seenForTesting(b.self!);
  });
  tearDown(() => clear(dir));

  Future<void> office() async {
    b.seenForTesting(a.self!);
    await a.foundOffice('Kaya Hukuk Bürosu');
    await a.admit(b.self!.deviceId, OfficeRole.lawyer);
    await until(() => b.ledger.members.length == 2);
  }

  /// [p] as it seems to be there, though no one answers at its door.
  OfficePeer dead(OfficePeer p) => OfficePeer(
    deviceId: p.deviceId,
    userId: p.userId,
    name: p.name,
    device: p.device,
    platform: p.platform,
    host: p.host,
    port: 9,
  );

  test('a talk of thousands goes a page at a time, both ways', () async {
    ChatMessage said(int i) => ChatMessage(
      id: Chat.newId(),
      by: 'x',
      device: 'x',
      byName: 'Av. Deniz Kaya',
      at: DateTime(2026, 10, 1).add(Duration(minutes: i)),
      text: 'Duruşma tutanağını dosyaya ekledim, bakar mısınız? $i',
    );
    final all = [for (var i = 0; i < 6000; i++) said(i)];
    final page = chatPage(all);
    expect(page.last.id, all.last.id);
    expect(page.length, lessThan(all.length));
    // With the ids of all the rest beside it, sealed, still one line.
    final line = jsonEncode({
      'sohbet': [for (final m in page) m.toJson()],
      'var': [for (var i = 0; i < 18000; i++) all[0].id],
    });
    expect(
      utf8.encode(line).length * 4 ~/ 3 + 200,
      lessThan(OfficeLink.maxLine),
    );

    await office();
    chatPageBytes = 2 * 1024;
    addTearDown(() => chatPageBytes = 320 * 1024);
    final talk = (await a.privateChat(b.self!.deviceId))!;
    await a.post(talk, text: 'ilk');
    await until(() => b.chats.of(talk.id)?.messages.length == 1);
    // Its sending done, else what is written next would go with it.
    await until(() => a.chats.pending.isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    a.lostForTesting(b.self!.deviceId);
    b.lostForTesting(a.self!.deviceId);
    for (var i = 0; i < 25; i++) {
      await a.post(a.chats.of(talk.id)!, text: 'a$i');
      await b.post(b.chats.of(talk.id)!, text: 'b$i');
    }
    expect(a.chats.of(talk.id)!.messages, hasLength(26));
    final waits = a.chats.of(talk.id)!.messages.last;
    expect(a.notReached(a.chats.of(talk.id)!, waits), 1);
    a.seenForTesting(b.self!);
    await a.retryPending();
    expect(a.chats.of(talk.id)!.messages, hasLength(51));
    expect(b.chats.of(talk.id)!.messages, hasLength(51));
    expect(a.chats.pending, isEmpty);
    expect(a.notReached(a.chats.of(talk.id)!, waits), 0);
  });

  test('a message written before the last read and come after it is '
      'unread', () async {
    await office();
    final talk = (await a.privateChat(b.self!.deviceId))!;
    await a.post(talk, text: 'bir');
    await until(() => b.chats.of(talk.id)?.messages.length == 1);
    final here = b.chats.of(talk.id)!;
    expect(b.chats.unread(here, b.me), 1);
    await b.post(here, text: 'aldım');
    await b.chats.markRead(here);
    expect(b.chats.unread(here, b.me), 0);
    // The writer's clock is an hour behind.
    final late = ChatMessage(
      id: Chat.newId(),
      by: a.me,
      device: a.self!.deviceId,
      byName: 'Av. Deniz Kaya',
      at: DateTime.now().subtract(const Duration(hours: 1)),
      text: 'iki',
    );
    final theirs = Chat.fromJson(here.toJson())!..messages.add(late);
    expect(
      await b.chats.merge(theirs, from: a.me, mayBroadcast: (_) => true),
      isTrue,
    );
    expect(b.chats.unread(here, b.me), 1);
    // Kept over a restart.
    final again = OfficeChats(
      file: () async => File('${dir.path}/mert-pc/m.json'),
    );
    await again.load();
    expect(again.unread(again.of(talk.id)!, b.me), 1);
  });

  test('a task\'s step that did not reach is sent again; an approval '
      'follows the delivery whatever the clocks say', () async {
    await office();
    await a.giveTask(title: 'Bilirkişi itirazı', to: [b.self!.deviceId]);
    await until(() => b.tasks.all.isNotEmpty);
    a.seenForTesting(dead(b.self!));
    await a.act(a.tasks.all.single, TaskEventKind.message, text: 'Acele');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    bool came() => b.tasks.all.single.timeline.any((e) => e.text == 'Acele');
    expect(came(), isFalse);
    a.seenForTesting(b.self!);
    await a.retryPending();
    await until(came);

    final ahead = DateTime.now().add(const Duration(minutes: 20));
    final approval = TaskEvent.create(
      TaskEventKind.approved,
      'x',
      'Av. Deniz Kaya',
      after: ahead,
    );
    expect(approval.at.isAfter(ahead), isTrue);
    // A clock days ahead is wrong, and not followed.
    final wrong = TaskEvent.create(
      TaskEventKind.approved,
      'x',
      'Av. Deniz Kaya',
      after: DateTime.now().add(const Duration(days: 30)),
    );
    expect(wrong.at.isBefore(ahead), isTrue);
  });

  test('a task\'s case offered twice is kept once, and one taken back is '
      'not sent', () async {
    await office();
    final details = File('${dir.path}/dosya.json')
      ..writeAsStringSync(jsonEncode({'esas': '2024/318'}));
    final paper = file('Rapor.pdf', 20 * 1024);
    final pack = TaskPackage([details.path, paper.path], const []);
    const kase = TaskCase(
      caseKey: 'k1',
      number: '2024/318',
      court: 'Antalya 3. Asliye Hukuk',
    );
    await a.giveTask(
      title: 'İnceleme',
      to: [b.self!.deviceId],
      cases: const [kase],
      packed: {'k1': pack},
    );
    await until(() => a.packages.pending.isEmpty && a.tasks.all.isNotEmpty);
    final id = a.tasks.all.single.id;
    await until(() => b.packages.received(id, 'k1') != null);
    final first = b.packages.receivedPaths(id, 'k1')!;
    // Its last word lost: offered again.
    a.packages.pending['$id|k1|${b.self!.deviceId}'] = pack.paths;
    await a.retryPending();
    await until(() => a.packages.pending.isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(b.packages.receivedPaths(id, 'k1')!.toSet(), first.toSet());
    expect(b.packages.received(id, 'k1')!.details['esas'], '2024/318');
    // As an older Folio left it, its second copy named "(2)".
    final twice = File('${dir.path}/dosya (2).json')
      ..writeAsStringSync(jsonEncode({'esas': '2024/319'}));
    expect(
      ReceivedCase.fromPaths([twice.path, paper.path])!.details['esas'],
      '2024/319',
    );

    // Given while away, and taken back before it is there.
    a.lostForTesting(b.self!.deviceId);
    await a.giveTask(
      title: 'Yanlış dosya',
      to: [b.self!.deviceId],
      cases: const [kase],
      packed: {'k1': pack},
    );
    final wrong = a.tasks.all.firstWhere((t) => t.title == 'Yanlış dosya');
    expect(await a.act(wrong, TaskEventKind.cancelled, text: 'Yanlış'), isNull);
    expect(a.packages.pending, isNotEmpty);
    a.seenForTesting(b.self!);
    await a.retryPending();
    expect(a.packages.pending, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(b.packages.receivedPaths(wrong.id, 'k1'), isNull);
  });

  test('a file that cannot be written there ends the transfer on both '
      'sides', () async {
    final t = (await a.send(b.self!, [file('a.pdf', 50 * 1024).path]))!;
    await until(() => b.incomingOffer.value != null);
    final offer = b.incomingOffer.value!;
    // Something in the way of the part.
    Directory('${dir.path}/mert-pc/gelen/.folio-parca/${offer.id}-0.part')
        .createSync(recursive: true);
    await b.acceptOffer(offer);
    await until(() => offer.finished && t.finished);
    expect(offer.state, TransferState.failed);
    expect(offer.reason, contains('yazılamadı'));
    expect(t.state, TransferState.failed);
  });

  test('the person\'s key reaches a device still writing down whom it came '
      'to know', () async {
    final one = await folio('Av. Deniz Yılmaz', 'bir4');
    final two = await folio('Av. Deniz Yılmaz', 'iki4');
    // The one that is given the key is slow at its disk.
    final taker = one.self!.userId.compareTo(two.self!.userId) < 0
        ? 'iki4'
        : 'bir4';
    _Known.slow = '/$taker/';
    addTearDown(() => _Known.slow = null);
    one.seenForTesting(two.self!);
    two.seenForTesting(one.self!);
    final asking = one.pair(two.self!)!;
    await until(() => two.incoming.value?.code != null && asking.code != null);
    final answering = two.incoming.value!;
    answering.confirm();
    asking.confirm();
    await until(() => asking.keyed != null && answering.keyed != null);
    expect(asking.keyed, isTrue);
    expect(answering.keyed, isTrue);
    expect(one.self!.userId, two.self!.userId);
  });

  test('a part that could not be taken is not said to be alike', () async {
    final pc = await folio('Av. Deniz Yılmaz', 'pc3');
    final phone = await folio('Av. Deniz Yılmaz', 'tel3');
    pc.seenForTesting(phone.self!);
    phone.seenForTesting(pc.self!);
    final asking = pc.pair(phone.self!)!;
    await until(
      () => phone.incoming.value?.code != null && asking.code != null,
    );
    final answering = phone.incoming.value!;
    answering.confirm();
    asking.confirm();
    // Told on both once the key was taken, not before.
    await until(() => asking.keyed != null && answering.keyed != null);
    expect(asking.keyed, isTrue);
    expect(answering.keyed, isTrue);
    expect(pc.self!.userId, phone.self!.userId);
    var broken = true;
    pc.ownParts['ajanda'] = OwnPart(
      export: () async => {'x': 1},
      merge: (_) async => false,
    );
    phone.ownParts['ajanda'] = OwnPart(
      export: () async => {'x': 1},
      merge: (_) async => broken ? throw StateError('bozuk') : false,
    );
    pc.seenForTesting(phone.self!);
    phone.seenForTesting(pc.self!);
    final there = phone.self!.deviceId, here = pc.self!.deviceId;
    await pc.syncOwn();
    await until(() => phone.failedParts[here] != null);
    expect(pc.synced[there], isNull);
    expect(pc.failedParts[there], {'ajanda'});
    expect(phone.synced[here], isNull);
    broken = false;
    await pc.syncOwn();
    await until(() => phone.synced[here] != null);
    expect(pc.synced[there], isNotNull);
    expect(pc.failedParts[there], isNull);
  });
}
