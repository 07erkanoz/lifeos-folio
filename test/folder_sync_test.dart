import 'dart:io';

import 'package:evrak_convert/services/office/office_identity.dart';
import 'package:evrak_convert/services/office/office_known.dart';
import 'package:evrak_convert/services/office/office_ledger.dart';
import 'package:evrak_convert/services/office/office_network.dart';
import 'package:evrak_convert/services/office/office_peer.dart';
import 'package:evrak_convert/services/office/office_task.dart';
import 'package:evrak_convert/services/office/office_chat.dart';
import 'package:evrak_convert/services/security/secret_store.dart';
import 'package:evrak_convert/services/sync/folder_sync.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/clear.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('folio_folders_'));
  tearDown(() => clear(dir));

  Future<OfficeNetwork> folio(String device) async {
    final net = OfficeNetwork(
      settings: () async => File('${dir.path}/$device/buro.json'),
      known: KnownDevices(file: () async => File('${dir.path}/$device/k.json')),
      ledger: OfficeLedger(
        file: () async => File('${dir.path}/$device/d.json'),
      ),
      tasks: OfficeTasks(file: () async => File('${dir.path}/$device/g.json')),
      chats: OfficeChats(file: () async => File('${dir.path}/$device/m.json')),
    );
    Directory('${dir.path}/$device/gelen').createSync(recursive: true);
    net.inbox = () async => Directory('${dir.path}/$device/gelen');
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

  /// [step] named: on a slow runner the one it stopped at is said.
  Future<void> until(bool Function() done, String step) async {
    for (var i = 0; i < 1500 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue, reason: step);
  }

  FolderSync folders(OfficeNetwork net, String device) => FolderSync(
    network: net,
    file: () async => File('${dir.path}/$device/senkron.json'),
    bin: () async => Directory('${dir.path}/$device/cop'),
    root: () => '${dir.path}/$device/Senkron',
  );

  test(
    'a folder kept alike: new, changed, taken off, and changed on both',
    () async {
      final pc = await folio('masaustu'), phone = await folio('telefon');
      pc.seenForTesting(phone.self!);
      phone.seenForTesting(pc.self!);
      final asking = pc.pair(phone.self!)!;
      await until(
        () => phone.incoming.value?.code != null && asking.code != null,
        'kod iki cihazda',
      );
      phone.incoming.value!.confirm();
      asking.confirm();
      await until(() => asking.keyed != null, 'anahtar verildi');
      await until(() => pc.self!.userId == phone.self!.userId, 'aynı kişi');
      pc.seenForTesting(phone.self!);
      phone.seenForTesting(pc.self!);
      final onPc = folders(pc, 'masaustu'), onPhone = folders(phone, 'telefon');
      await onPc.start();
      await onPhone.start();
      final shared = Directory('${dir.path}/Dilekçeler')..createSync();
      File('${shared.path}/İtiraz.pdf').writeAsStringSync('ilk');
      Directory('${shared.path}/2026').createSync();
      File('${shared.path}/2026/Cevap.udf').writeAsStringSync('cevap');
      File('${shared.path}/notlar.tmp').writeAsStringSync('alınmaz');
      final f = (await onPc.share(shared.path))!;
      // One inside another is not kept alike.
      expect(onPc.whyNot('${shared.path}/2026'), isNotNull);
      await pc.syncOwn();
      await until(() => onPhone.offered.containsKey(f.id), 'paylaşım teklifi');
      await onPhone.join(f.id);
      final there = onPhone.folders[f.id]!.path;
      await phone.syncOwn();
      await until(
        () => File('$there/2026/Cevap.udf').existsSync(),
        'alt klasördeki dosya geldi',
      );
      await until(() => File('$there/İtiraz.pdf').existsSync(), 'dosya geldi');
      expect(File('$there/notlar.tmp').existsSync(), isFalse);
      // Changed on the phone: the computer's is replaced.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      File('$there/İtiraz.pdf').writeAsStringSync('telefonda düzeltildi');
      await phone.syncOwn();
      await until(
        () =>
            File('${shared.path}/İtiraz.pdf').readAsStringSync() ==
            'telefonda düzeltildi',
        'telefondaki değişiklik masaüstüne',
      );
      // Taken off on the computer: to the bin on the phone.
      File('${shared.path}/2026/Cevap.udf').deleteSync();
      await pc.syncOwn();
      await until(
        () => !File('$there/2026/Cevap.udf').existsSync(),
        'silinen telefondan kalktı',
      );
      final bin = Directory('${dir.path}/telefon/cop');
      expect(
        bin
            .listSync(recursive: true)
            .whereType<File>()
            .map((e) => e.uri.pathSegments.last),
        contains('Cevap.udf'),
      );
      // Brought back on the computer: it comes again, and stays on both.
      File('${shared.path}/2026/Cevap.udf').writeAsStringSync('cevap');
      await pc.syncOwn();
      await until(
        () => File('$there/2026/Cevap.udf').existsSync(),
        'geri getirilen geldi',
      );
      for (var i = 0; i < 2; i++) {
        await phone.syncOwn();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await pc.syncOwn();
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
      expect(File('${shared.path}/2026/Cevap.udf').existsSync(), isTrue);
      expect(File('$there/2026/Cevap.udf').existsSync(), isTrue);
      // Taken off on the computer, the phone's not to be moved now (its
      // folder not written to): not sent back, and gone once it can be.
      if (Platform.isLinux || Platform.isMacOS) {
        File('${shared.path}/2026/Cevap.udf').deleteSync();
        Process.runSync('chmod', ['555', '$there/2026']);
        for (var i = 0; i < 2; i++) {
          await pc.syncOwn();
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await phone.syncOwn();
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        expect(File('$there/2026/Cevap.udf').existsSync(), isTrue);
        expect(File('${shared.path}/2026/Cevap.udf').existsSync(), isFalse);
        Process.runSync('chmod', ['755', '$there/2026']);
        await pc.syncOwn();
        await until(
          () => !File('$there/2026/Cevap.udf').existsSync(),
          'yazılabilince kalktı',
        );
        expect(File('${shared.path}/2026/Cevap.udf').existsSync(), isFalse);
      }
      // Changed on both before they met: both kept.
      File('${shared.path}/İtiraz.pdf').writeAsStringSync('masaüstünde');
      File('$there/İtiraz.pdf').writeAsStringSync('telefonda');
      await pc.syncOwn();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await phone.syncOwn();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await pc.syncOwn();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      List<String> words(String folder) => [
        for (final e in Directory(folder).listSync())
          if (e is File && e.path.contains('İtiraz')) e.readAsStringSync(),
      ]..sort();
      await until(
        () => words(shared.path).length == 2 && words(there).length == 2,
        'iki taraftaki değişiklik ikisinde de',
      );
      expect(words(shared.path), ['masaüstünde', 'telefonda']);
      expect(words(there), words(shared.path));
    },
  );

  test('three devices: one that was away takes the newer, never the other '
      'way round', () async {
    final pc = await folio('masaustu'),
        phone = await folio('telefon'),
        laptop = await folio('dizustu');
    void near(OfficeNetwork a, OfficeNetwork b) {
      a.seenForTesting(b.self!);
      b.seenForTesting(a.self!);
    }

    void apart(OfficeNetwork a, OfficeNetwork b) {
      a.lostForTesting(b.self!.deviceId);
      b.lostForTesting(a.self!.deviceId);
    }

    for (final other in [phone, laptop]) {
      near(pc, other);
      final asking = pc.pair(other.self!)!;
      await until(
        () => other.incoming.value?.code != null && asking.code != null,
        'kod iki cihazda',
      );
      other.incoming.value!.confirm();
      asking.confirm();
      await until(() => asking.keyed != null, 'anahtar verildi');
      await until(() => pc.self!.userId == other.self!.userId, 'aynı kişi');
      near(pc, other);
    }
    await until(() => pc.self!.userId == phone.self!.userId, 'üçü aynı kişi');
    near(pc, phone);
    final onPc = folders(pc, 'masaustu'),
        onPhone = folders(phone, 'telefon'),
        onLaptop = folders(laptop, 'dizustu');
    for (final f in [onPc, onPhone, onLaptop]) {
      await f.start();
      addTearDown(f.dispose);
    }
    final shared = Directory('${dir.path}/Dilekçeler')..createSync();
    final here = File('${shared.path}/Dava.udf')..writeAsStringSync('v1');
    final f = (await onPc.share(shared.path))!;
    await pc.syncOwn();
    await until(
      () =>
          onPhone.offered.containsKey(f.id) &&
          onLaptop.offered.containsKey(f.id),
      'paylaşım teklifi',
    );
    await onPhone.join(f.id);
    await onLaptop.join(f.id);
    final there = File('${onPhone.folders[f.id]!.path}/Dava.udf'),
        third = File('${onLaptop.folders[f.id]!.path}/Dava.udf');
    String read(File f) => f.existsSync() ? f.readAsStringSync() : '-';

    /// Rounds of syncing until [done]; then two more, which change nothing.
    Future<void> rounds(
      List<OfficeNetwork> nets,
      bool Function() done,
      String step,
    ) async {
      Future<void> round() async {
        for (final n in nets) {
          await n.syncOwn();
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }

      for (var i = 0; i < 25 && !done(); i++) {
        await round();
      }
      String now() => '$step: ${read(here)} | ${read(there)} | ${read(third)}';
      expect(done(), isTrue, reason: now());
      await round();
      await round();
      expect(done(), isTrue, reason: 'kalıcı değil, ${now()}');
    }

    bool all(String text) => [here, there, third].every((f) => read(f) == text);
    final every = [pc, phone, laptop];
    await rounds(every, () => all('v1'), 'başlangıç');

    // Changed while the phone is away; the phone takes it once back.
    apart(pc, phone);
    here.writeAsStringSync('v2 masaüstünde');
    await rounds(
      [pc, laptop],
      () => read(third) == 'v2 masaüstünde',
      'telefon yokken',
    );
    expect(read(there), 'v1');
    near(pc, phone);
    await rounds(every, () => all('v2 masaüstünde'), 'telefon dönünce');
    there.writeAsStringSync('v3 telefonda');
    await rounds(every, () => all('v3 telefonda'), 'telefonda düzenlenince');

    // Taken off everywhere, then made again while the phone is away: the
    // phone's old word of the taking off does not take it off again.
    here.deleteSync();
    await rounds(
      every,
      () => [here, there, third].every((f) => !f.existsSync()),
      'silinince',
    );
    apart(pc, phone);
    here.writeAsStringSync('v3 telefonda');
    await rounds([pc, laptop], () => third.existsSync(), 'geri getirilince');
    near(pc, phone);
    await rounds(every, () => all('v3 telefonda'), 'geri gelen üçünde');

    // Changed on two while apart: neither is lost.
    apart(pc, phone);
    here.writeAsStringSync('masaüstünün');
    await rounds(
      [pc, laptop],
      () => read(third) == 'masaüstünün',
      'yine telefon yokken',
    );
    there.writeAsStringSync('telefonun');
    near(pc, phone);
    Set<String> words(File f) => {
      for (final e in f.parent.listSync())
        if (e is File) e.readAsStringSync(),
    };
    await rounds(
      every,
      () => [
        here,
        there,
        third,
      ].every((f) => words(f).containsAll({'masaüstünün', 'telefonun'})),
      'ikisi de duruyor',
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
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
