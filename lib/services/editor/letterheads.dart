import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../models/document_model.dart';
import 'doc_model_json.dart';
import '../platform/app_directories.dart';
import '../platform/shared_list_file.dart';

/// A letterhead the lawyer designed once, to head their documents with: a
/// header's paragraphs and pictures, kept at the quality they were put in.
class Letterhead {
  const Letterhead({
    required this.id,
    required this.name,
    required this.blocks,
    this.isDefault = false,
  });

  final String id;
  final String name;
  final List<DocBlock> blocks;

  /// Put on every new document.
  final bool isDefault;

  bool get hasPicture => blocks.any((b) => b.type == DocBlockType.image);

  /// The first line of its text, to tell one from another in a list.
  String get summary => blocks
      .map((b) => b.plainText.trim())
      .firstWhere((t) => t.isNotEmpty, orElse: () => '');

  Letterhead copyWith({
    String? name,
    List<DocBlock>? blocks,
    bool? isDefault,
  }) => Letterhead(
    id: id,
    name: name ?? this.name,
    blocks: blocks ?? this.blocks,
    isDefault: isDefault ?? this.isDefault,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (isDefault) 'default': true,
    'header': DocModelJson.encode(DocModel(blocks: blocks)),
  };

  static Letterhead? fromJson(Map<String, Object?> json) {
    final id = json['id'], name = json['name'];
    final model = DocModelJson.decode(json['header']);
    if (id is! String || name is! String || model == null) return null;
    return Letterhead(
      id: id,
      name: name,
      blocks: model.blocks,
      isDefault: json['default'] == true,
    );
  }
}

/// The letterheads, in one file beside the kept passages, so they can be
/// backed up or taken to another machine without knowing the app.
class LetterheadStore extends ChangeNotifier {
  LetterheadStore({required this.file}) : _disk = _diskOf(file);

  /// One that never reaches the disk. Used by tests, where a real file write
  /// never finishes under the fake clock.
  @visibleForTesting
  LetterheadStore.memory() : file = File(''), _disk = _diskOf(File('')) {
    _loaded = true;
  }

  final File file;

  /// The file, which every Folio window changes as it is on disk.
  final SharedListFile<Letterhead> _disk;

  static SharedListFile<Letterhead> _diskOf(File file) => SharedListFile(
    file,
    decode: Letterhead.fromJson,
    encode: (one) => one.toJson(),
  );
  var _all = <Letterhead>[];
  var _loaded = false;

  List<Letterhead> get all => List.unmodifiable(_all);

  Letterhead? get defaultOne => _all.where((one) => one.isDefault).firstOrNull;

  static LetterheadStore? _shared;

  static Future<LetterheadStore> shared() async {
    final already = _shared;
    if (already != null) {
      await already.load();
      return already;
    }
    final folder = await folioSupportDirectory();
    final store = LetterheadStore(
      file: File(p.join(folder.path, 'antetler.json')),
    );
    await store.load();
    return _shared = store;
  }

  /// The shared one read from its file again, when there is one: another
  /// own device's copy was written there (Senkron).
  static Future<void> reloadShared() async {
    final store = _shared;
    if (store == null) return;
    store._loaded = false;
    await store.load();
  }

  @visibleForTesting
  static void useShared(LetterheadStore? store) => _shared = store;

  /// Read from the file, again when another window wrote it since. A
  /// damaged file must not stop the editor opening: it loads as none, and
  /// is copied aside before it is written over (SharedListFile).
  Future<void> load() async {
    if (_loaded && !await _disk.stale()) return;
    _all = await _disk.read();
    _loaded = true;
    notifyListeners();
  }

  /// [change] made to the letterheads as the file holds them now, what
  /// other windows kept since among them, and written.
  Future<void> _change(void Function() change) async {
    _all = await _disk.change(_all, (fresh) {
      _all = fresh;
      change();
      return _all;
    });
    _loaded = true;
    notifyListeners();
  }

  Letterhead? byName(String name) {
    final want = name.trim().toLowerCase();
    return _all.where((one) => one.name.toLowerCase() == want).firstOrNull;
  }

  /// Keeps [blocks] as the letterhead called [name], in place of one already
  /// called so.
  Future<Letterhead> save(String name, List<DocBlock> blocks) async {
    final trimmed = name.trim().isEmpty ? 'Antet' : name.trim();
    late Letterhead one;
    await _change(() {
      final existing = byName(trimmed);
      one =
          existing?.copyWith(name: trimmed, blocks: blocks) ??
          Letterhead(
            id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
            name: trimmed,
            blocks: blocks,
            isDefault: _all.isEmpty,
          );
      _all = existing == null
          ? [..._all, one]
          : [for (final x in _all) x.id == one.id ? one : x];
    });
    return one;
  }

  Future<void> rename(String id, String to) async {
    if (to.trim().isEmpty) return;
    await _change(() {
      _all = [
        for (final x in _all) x.id == id ? x.copyWith(name: to.trim()) : x,
      ];
    });
  }

  Future<void> remove(String id) => _change(() {
    _all = [
      for (final x in _all)
        if (x.id != id) x,
    ];
  });

  /// Makes [id] the one new documents get, or none when null.
  Future<void> makeDefault(String? id) => _change(() {
    _all = [for (final x in _all) x.copyWith(isDefault: x.id == id)];
  });
}
