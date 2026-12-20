import 'dart:io';

import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evrak_convert/models/document_model.dart';
import 'package:evrak_convert/services/editor/letterheads.dart';
import 'package:evrak_convert/services/editor/snippets.dart';

/// Folio's main window, every editor window and every preview window are
/// processes of their own, each with its own copy of the kept passages and
/// the letterheads. Two stores on one file stand for two windows here: what
/// one of them keeps must not be lost when the other writes.
void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('pencere-'));
  tearDown(() async => dir.delete(recursive: true));

  Delta text(String s) => Delta()..insert('$s\n');

  group('kept passages', () {
    File file() => File('${dir.path}/kaliplar.json');
    Future<SnippetStore> window() async {
      final store = SnippetStore(file: file());
      await store.load();
      return store;
    }

    test('what each window adds is kept', () async {
      final a = await window();
      final b = await window();
      await b.add('Vekalet', text('Vekaletname ektedir.'));
      await a.add('İhtar', text('İhtar olunur.'));
      final names = [for (final s in (await window()).all) s.name]..sort();
      expect(names, ['Vekalet', 'İhtar']);
      // And the window that wrote last knows of the other's.
      expect(a.all.map((s) => s.name), contains('Vekalet'));
    });

    test('a use counted in one window keeps what another added', () async {
      final a = await window();
      final first = await a.add('İhtar', text('İhtar olunur.'));
      final b = await window();
      await b.add('Vekalet', text('Vekaletname ektedir.'));
      await a.reached(first.id);
      final all = (await window()).all;
      expect(all.map((s) => s.name), containsAll(['İhtar', 'Vekalet']));
      expect(all.firstWhere((s) => s.name == 'İhtar').used, 1);
    });

    test('uses counted in two windows add up', () async {
      final a = await window();
      final first = await a.add('İhtar', text('İhtar olunur.'));
      final b = await window();
      await a.reached(first.id);
      await b.reached(first.id);
      expect((await window()).all.single.used, 2);
    });

    test('a window opened again sees what another added since', () async {
      final a = await window();
      final b = await window();
      await b.add('Vekalet', text('Vekaletname ektedir.'));
      // SnippetStore.shared() loads again each time it is asked for.
      await a.load();
      expect(a.all.map((s) => s.name), ['Vekalet']);
    });

    test('a file that cannot be read is kept, not written over', () async {
      await file().writeAsString('[{"ad": "yarım');
      final a = await window();
      expect(a.all, isEmpty);
      await a.add('İhtar', text('İhtar olunur.'));
      final kept = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('kaliplar.json.bozuk'))
          .toList();
      expect(kept, hasLength(1));
      expect(kept.single.readAsStringSync(), '[{"ad": "yarım');
    });
  });

  group('letterheads', () {
    File file() => File('${dir.path}/antetler.json');
    Future<LetterheadStore> window() async {
      final store = LetterheadStore(file: file());
      await store.load();
      return store;
    }

    List<DocBlock> head(String s) => [DocBlock(plainText: s)];

    test('what each window keeps is kept', () async {
      final a = await window();
      final b = await window();
      await b.save('Büro', head('AV. DENİZ KAYA'));
      await a.save('Şube', head('ANTALYA ŞUBESİ'));
      final names = [for (final l in (await window()).all) l.name]..sort();
      expect(names, ['Büro', 'Şube']);
    });

    test('a default chosen in one window keeps what another kept', () async {
      final a = await window();
      final first = await a.save('Büro', head('AV. DENİZ KAYA'));
      final b = await window();
      final second = await b.save('Şube', head('ANTALYA ŞUBESİ'));
      await a.makeDefault(second.id);
      final all = (await window()).all;
      expect(all.map((l) => l.id), containsAll([first.id, second.id]));
      expect(all.where((l) => l.isDefault).single.id, second.id);
    });
  });
}
