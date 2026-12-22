import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart' as hash;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../library/file_library.dart';
import '../office/office_network.dart';
import '../office/office_transfer.dart';
import '../platform/app_directories.dart';
import '../uyap/uyap_case_store.dart' show UyapSettings;
import '../../models/json_shape.dart';

/// A folder kept alike on the person's own devices.
class SyncedFolder {
  const SyncedFolder({
    required this.id,
    required this.name,
    required this.path,
    this.since,
  });
  final String id, name, path;

  /// Joined for what comes from now on only (a phone's choice): files
  /// changed before this are not fetched.
  final DateTime? since;

  Map<String, Object?> toJson() => {
    'id': id,
    'ad': name,
    'yol': path,
    if (since != null) 'since': since!.millisecondsSinceEpoch,
  };

  static SyncedFolder? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['yol'] is! String) return null;
    return SyncedFolder(
      id: j['id'] as String,
      name: '${j['ad'] ?? ''}',
      path: ownPath(j['yol'] as String),
      since: j['since'] is int
          ? DateTime.fromMillisecondsSinceEpoch(j['since'] as int)
          : null,
    );
  }
}

/// A folder another of the person's devices keeps alike and this one not
/// yet.
class OfferedFolder {
  const OfferedFolder(this.id, this.name, this.from, this.fromName);
  final String id, name, from, fromName;
}

/// What a file is at: its contents' hash ([hash] null when it was taken
/// off) and how many changes of each device it holds ([seen]). A device
/// counts its own changes only, so that of two versions the one that holds
/// every change of the other is the newer, however many devices there are
/// and in whatever order they met; two that each hold a change the other
/// has not were changed on both.
class FileVersion {
  const FileVersion(this.hash, this.seen);
  final String? hash;
  final Map<String, int> seen;

  /// Changed here, on [device], to [hash].
  FileVersion changed(String device, String? hash) =>
      FileVersion(hash, {...seen, device: (seen[device] ?? 0) + 1});

  /// [hash], holding the changes of both.
  FileVersion withSeen(Map<String, int> other, String? hash) =>
      FileVersion(hash, {
        ...seen,
        for (final MapEntry(:key, :value) in other.entries)
          key: max(value, seen[key] ?? 0),
      });

  static bool _holds(Map<String, int> a, Map<String, int> b) =>
      b.entries.every((e) => (a[e.key] ?? 0) >= e.value);

  /// Whether [a] holds all of [b] and more.
  static bool newer(Map<String, int> a, Map<String, int> b) =>
      _holds(a, b) && !_holds(b, a);

  static Map<String, int>? seenFrom(Object? j) => j is! Map
      ? null
      : {
          for (final MapEntry(:key, :value) in j.entries)
            if (value is int && value > 0) '$key': value,
        };

  Map<String, Object?> toJson() => {'h': ?hash, 'v': seen};

  static FileVersion? fromJson(Object? j) => j is! Map
      ? null
      : FileVersion(
          j['h'] is String ? j['h'] as String : null,
          seenFrom(j['v']) ?? const {},
        );
}

/// Senkron's folders (docs/buro.md): each device sends the other what it
/// has newer, by the file's contents; what both changed is kept twice,
/// the other's copy under the name of the device it came from; a file
/// taken off on one goes to Senkron's bin on the other, for thirty days.
class FolderSync extends ChangeNotifier {
  FolderSync({
    OfficeNetwork? network,
    Future<File> Function()? file,
    Future<Directory> Function()? bin,
    String Function()? root,
  }) : _net = network ?? OfficeNetwork.instance,
       _file = file ?? _defaultFile,
       _bin = bin ?? _defaultBin,
       _root = root ?? _defaultRoot;

  static final instance = FolderSync();

  static Future<File> _defaultFile() async => File(
    p.join((await folioSupportDirectory()).path, 'senkron_klasorler.json'),
  );
  static Future<Directory> _defaultBin() async =>
      Directory(p.join((await folioSupportDirectory()).path, 'senkron-cop'));

  /// Where a folder joined from another device is put: beside UYAP's.
  static String _defaultRoot() =>
      p.join(p.dirname(UyapSettings.instance.folder), 'Senkron');

  final OfficeNetwork _net;
  final Future<File> Function() _file;
  final Future<Directory> Function() _bin;
  final String Function() _root;

  /// A folder made here, for the library to search.
  void Function(String path)? onAdded;

  final folders = <String, SyncedFolder>{};
  final offered = <String, OfferedFolder>{};

  /// Folder → file (relative, '/') → its contents' hash as last alike.
  final _base = <String, Map<String, String>>{};

  /// Folder → file → when it was taken off.
  final _removed = <String, Map<String, int>>{};

  /// Folder → file → its version here, one taken off too.
  final _versions = <String, Map<String, FileVersion>>{};

  /// File → (size, modified, hash): hashed again only when changed.
  final _hashes = <String, (int, int, String)>{};

  /// Folder → how many files it has, as last counted.
  final counts = <String, int>{};

  static const part = 'klasorler';
  static const binLife = Duration(days: 30);
  bool _loaded = false;
  Timer? _look;

  Future<void> start() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file();
      if (await file.exists()) {
        final j = jsonDecode(await file.readAsString());
        if (j is Map) {
          for (final f in (jsonList(j['klasorler']))) {
            final folder = SyncedFolder.fromJson(f);
            if (folder != null) folders[folder.id] = folder;
          }
          (j['taban'] as Map? ?? const {}).forEach(
            (id, m) => _base['$id'] = (m as Map).cast<String, String>(),
          );
          (j['silinen'] as Map? ?? const {}).forEach(
            (id, m) => _removed['$id'] = (m as Map).cast<String, int>(),
          );
          (j['surum'] as Map? ?? const {}).forEach(
            (id, m) => _versions['$id'] = {
              for (final e in (m as Map).entries)
                '${e.key}': ?FileVersion.fromJson(e.value),
            },
          );
        }
      }
    } catch (_) {}
    _net.ownParts[part] = OwnPart(export: _export, merge: _merge);
    _net.onOwnFiles = (t) => unawaited(_came(t));
    // The other put what this one sent in place: alike now, so that a
    // change made there next is not taken here for one made on both.
    _net.ownAnswers['klasor-yerlesti'] = (asked) async {
      final f = folders['${asked['klasor']}'];
      final placed = asked['dosyalar'];
      if (f != null && placed is Map) {
        final base = _base[f.id] ??= {};
        final index = await _index(f);
        placed.forEach((rel, sum) {
          if (index['$rel']?.$3 == sum) base['$rel'] = '$sum';
        });
        await _save();
      }
      return (<String, Object?>{'tamam': true}, null);
    };
    unawaited(_clearStaging());
    unawaited(_emptyBin());
    // Files changed on disk are looked for now and then.
    _look = Timer.periodic(const Duration(minutes: 2), (_) {
      if (folders.isNotEmpty) unawaited(_net.syncOwn());
    });
  }

  @override
  void dispose() {
    _look?.cancel();
    super.dispose();
  }

  Future<void> _saving = Future.value();
  Future<void> _save() => _saving = _saving
      .then((_) async {
        final file = await _file();
        await file.parent.create(recursive: true);
        final part = File('${file.path}.part');
        await part.writeAsString(
          jsonEncode({
            'klasorler': [for (final f in folders.values) f.toJson()],
            'taban': _base,
            'silinen': _removed,
            'surum': _versions,
          }),
          flush: true,
        );
        await part.rename(file.path);
      })
      .catchError((Object _) {});

  static String _newId() {
    final r = Random.secure();
    return [
      for (var i = 0; i < 8; i++)
        r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// Why [path] cannot be kept alike, or null: one folder kept alike is
  /// never inside another, or its files would be counted twice.
  String? whyNot(String path) {
    for (final f in folders.values) {
      if (p.equals(f.path, path)) return null;
      if (p.isWithin(f.path, path) || p.isWithin(path, f.path)) {
        return '“${f.name}” ile iç içe; iç içe klasörler eşitlenmez.';
      }
    }
    return null;
  }

  /// Starts keeping [path] alike on the person's other devices; null when
  /// it is inside or around one already (see [whyNot]).
  Future<SyncedFolder?> share(String path) async {
    final kept = folders.values.where((f) => p.equals(f.path, path));
    if (kept.isNotEmpty) return kept.first;
    if (whyNot(path) != null) return null;
    final f = SyncedFolder(id: _newId(), name: p.basename(path), path: path);
    folders[f.id] = f;
    await _save();
    notifyListeners();
    unawaited(_net.syncOwn());
    return f;
  }

  /// Keeps an offered folder here too, under Senkron's folder; with
  /// [existing] false only what changes from now on comes. Why not, when
  /// it cannot be.
  Future<String?> join(String id, {bool existing = true}) async {
    final o = offered[id];
    if (o == null || folders.containsKey(id)) return null;
    var dir = Directory(p.join(_root(), _safeName(o.name)));
    for (var n = 2; await dir.exists(); n++) {
      dir = Directory(p.join(_root(), '${_safeName(o.name)} ($n)'));
    }
    // Not inside a folder kept alike already, nor around one.
    final why = whyNot(dir.path);
    if (why != null) return why;
    offered.remove(id);
    await dir.create(recursive: true);
    folders[id] = SyncedFolder(
      id: id,
      name: o.name,
      path: dir.path,
      since: existing ? null : DateTime.now(),
    );
    await _save();
    onAdded?.call(dir.path);
    notifyListeners();
    unawaited(_net.syncOwn());
    return null;
  }

  /// Keeps it no more; its files stay where they are.
  Future<void> stop(String id) async {
    folders.remove(id);
    _base.remove(id);
    _removed.remove(id);
    _versions.remove(id);
    await _save();
    notifyListeners();
  }

  static String _safeName(String name) {
    final s = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim();
    return s.isEmpty || s == '.' || s == '..' ? 'Klasör' : s;
  }

  /// [rel] as a path inside [folder], or null when it would lead out.
  static String? _inside(String folder, String rel) {
    final parts = rel.split('/');
    if (parts.any((s) => s.isEmpty || s == '.' || s == '..')) return null;
    if (parts.any((s) => s.contains('\\') || s.contains(':'))) return null;
    final full = p.joinAll([folder, ...parts]);
    return p.isWithin(folder, full) ? full : null;
  }

  /// A folder's files the library reads, by their path inside it.
  Future<Map<String, (int, int, String)>> _index(SyncedFolder f) async {
    final dir = Directory(f.path);
    if (!await dir.exists()) return const {};
    final stats = <String, FileStat>{};
    await for (final e in dir.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: f.path).replaceAll('\\', '/');
      if (rel.split('/').any((s) => s.startsWith('.'))) continue;
      if (!FileLibrary.supports(e.path)) continue;
      stats[rel] = await e.stat();
    }
    bool same(String rel) {
      final h = _hashes[p.join(f.path, rel)], st = stats[rel]!;
      return h != null &&
          h.$1 == st.size &&
          h.$2 == st.modified.millisecondsSinceEpoch;
    }

    final stale = <String>[
      for (final rel in stats.keys)
        if (!same(rel)) p.join(f.path, rel),
    ];
    if (stale.isNotEmpty) {
      final sums = await _hashApart(stale);
      for (final path in stale) {
        final st = stats[p.relative(path, from: f.path).replaceAll('\\', '/')]!;
        final sum = sums[path];
        if (sum != null) {
          _hashes[path] = (st.size, st.modified.millisecondsSinceEpoch, sum);
        }
      }
    }
    final out = <String, (int, int, String)>{
      for (final rel in stats.keys) rel: ?_hashes[p.join(f.path, rel)],
    };
    // What was alike and is gone is taken off on the others too: gone from
    // the folder, not only unread now (held open, not allowed, a cloud
    // file not brought down), which is no removal.
    final base = _base[f.id] ??= {};
    final gone = [
      for (final rel in base.keys)
        if (!stats.containsKey(rel)) rel,
    ];
    final removed = _removed[f.id] ??= {};
    // One here again (brought back from the bin, made anew) is no longer
    // taken off: said so, it would go from the others and then from here.
    final back = [
      for (final rel in removed.keys)
        if (stats.containsKey(rel)) rel,
    ];
    var counted = false;
    if (_net.self?.deviceId case final me?) {
      final versions = _versions[f.id] ??= {};
      for (final MapEntry(key: rel, value: (_, _, sum)) in out.entries) {
        final kept = versions[rel];
        if (kept?.hash == sum) continue;
        // Kept alike before versions were counted: no change of this
        // device's, or it would seem newer than a real one elsewhere.
        versions[rel] = kept == null && base[rel] == sum
            ? FileVersion(sum, const {})
            : (kept ?? const FileVersion(null, {})).changed(me, sum);
        counted = true;
      }
      for (final rel in gone) {
        versions[rel] = (versions[rel] ?? const FileVersion(null, {})).changed(
          me,
          null,
        );
      }
    }
    if (gone.isNotEmpty || back.isNotEmpty || counted) {
      for (final rel in gone) {
        base.remove(rel);
        removed[rel] = DateTime.now().millisecondsSinceEpoch;
      }
      back.forEach(removed.remove);
      unawaited(_save());
    }
    counts[f.id] = out.length;
    return out;
  }

  // Not inside an async body: there the closure would hold its futures,
  // which cannot go to another isolate.
  static Future<Map<String, String>> _hashApart(List<String> paths) =>
      Isolate.run(() => _hashAll(paths));

  static Map<String, String> _hashAll(List<String> paths) {
    final out = <String, String>{};
    for (final path in paths) {
      try {
        out[path] = hash.sha256
            .convert(File(path).readAsBytesSync())
            .toString();
      } catch (_) {}
    }
    return out;
  }

  Future<Object?> _export() async => {
    'cihaz': _net.self?.deviceId,
    'ad': _net.self?.device,
    'klasorler': [
      for (final f in folders.values)
        {
          'id': f.id,
          'ad': f.name,
          if (f.since != null) 'since': f.since!.millisecondsSinceEpoch,
          'dizin': {
            for (final e in (await _index(f)).entries)
              e.key: [e.value.$1, e.value.$2, e.value.$3],
          },
          'silinen': _removed[f.id] ?? const <String, int>{},
          'surum': {
            for (final e in (_versions[f.id] ?? const {}).entries)
              e.key: e.value.seen,
          },
        },
    ],
  };

  Future<bool> _merge(Object? theirs) async {
    if (theirs is! Map || theirs['cihaz'] is! String) return false;
    final from = theirs['cihaz'] as String;
    final fromName = '${theirs['ad'] ?? ''}';
    var changed = false;
    for (final t in (jsonList(theirs['klasorler']))) {
      if (t is! Map || t['id'] is! String) continue;
      final id = t['id'] as String;
      final mine = folders[id];
      if (mine == null) {
        if (!offered.containsKey(id)) {
          offered[id] = OfferedFolder(id, '${t['ad'] ?? ''}', from, fromName);
          changed = true;
        }
        continue;
      }
      await _alike(mine, t, from, fromName);
    }
    if (changed) notifyListeners();
    return changed;
  }

  /// What one folder needs between this device and [from].
  Future<void> _alike(
    SyncedFolder f,
    Map theirs,
    String from,
    String fromName,
  ) async {
    final index = await _index(f);
    final base = _base[f.id] ??= {};
    final removedHere = _removed[f.id] ??= {};
    final theirIndex = <String, (int, int, String)>{
      for (final e in (theirs['dizin'] as Map? ?? const {}).entries)
        if (e.value is List && (e.value as List).length == 3)
          '${e.key}': (
            (e.value as List)[0] as int,
            (e.value as List)[1] as int,
            '${(e.value as List)[2]}',
          ),
    };
    final theirRemoved = (theirs['silinen'] as Map? ?? const {})
        .cast<String, Object?>();
    final theirSince = theirs['since'] is int ? theirs['since'] as int : null;
    // Null from an older Folio, which counts none: told by what was last
    // alike, as it does itself.
    final theirSeen = theirs['surum'] is Map ? theirs['surum'] as Map : null;
    final versions = _versions[f.id] ??= {};
    Map<String, int> seenHere(String rel) => versions[rel]?.seen ?? const {};
    Map<String, int> seenThere(String rel) =>
        FileVersion.seenFrom(theirSeen?[rel]) ?? const {};
    // Taken off there after it was last alike, and not changed here since:
    // to the bin here.
    for (final MapEntry(key: rel, value: at) in theirRemoved.entries) {
      final mineNow = index[rel];
      if (at is! int || mineNow == null) continue;
      // By what each holds, not by the two clocks: a file brought back
      // since holds the taking off, and stays.
      if (theirSeen != null
          ? !FileVersion.newer(seenThere(rel), seenHere(rel))
          : base[rel] != mineNow.$3) {
        continue;
      }
      // Not moved (held open, not allowed): left as it was, to be tried
      // again next time, not taken for gone and so sent back as new.
      if (!await _toBin(f, rel)) continue;
      index.remove(rel);
      base.remove(rel);
      removedHere[rel] = at;
      versions[rel] = theirSeen != null
          ? FileVersion(null, seenThere(rel))
          : (versions[rel] ?? const FileVersion(null, {})).changed(from, null);
    }
    // What this device has that they have not, or older.
    final push = <String>[];
    for (final MapEntry(key: rel, value: mine) in index.entries) {
      final there = theirIndex[rel];
      if (there == null) {
        // Taken off there and not changed here since: going to the bin.
        if (theirRemoved.containsKey(rel) &&
            (theirSeen != null
                ? FileVersion.newer(seenThere(rel), seenHere(rel))
                : base[rel] == mine.$3)) {
          continue;
        }
        if (theirSince != null && mine.$2 < theirSince) continue;
        push.add(rel);
      } else if (there.$3 == mine.$3) {
        base[rel] = mine.$3;
        versions[rel] = (versions[rel] ?? const FileVersion(null, {})).withSeen(
          seenThere(rel),
          mine.$3,
        );
      } else if (theirSeen != null) {
        if (FileVersion.newer(seenHere(rel), seenThere(rel))) {
          push.add(rel);
        } else if (!FileVersion.newer(seenThere(rel), seenHere(rel)) &&
            (_net.self?.deviceId ?? '').compareTo(from) < 0) {
          // Changed on both: as below.
          push.add(rel);
        }
      } else if (there.$3 == base[rel]) {
        // Changed here only.
        push.add(rel);
      } else if (mine.$3 == base[rel]) {
        // Changed there only: theirs comes.
      } else if ((_net.self?.deviceId ?? '').compareTo(from) < 0) {
        // Changed on both: this device's goes under the name, and theirs,
        // kept as it comes, under the name of the device it was on.
        push.add(rel);
      }
    }
    unawaited(_save());
    // A name a Windows folder cannot hold (a ":" in it) stays here: one such
    // file stopped every folder after it, again at each round.
    push.removeWhere((rel) => _inside(f.path, rel) == null);
    if (push.isEmpty) return;
    final peer = _net.ownOnline.where((p) => p.deviceId == from).firstOrNull;
    if (peer == null) return;
    // In batches: one offer of hundreds of files would be one long wait.
    for (var i = 0; i < push.length; i += 50) {
      final batch = push.sublist(i, min(i + 50, push.length));
      // Taken as alike only when the other says it put them in place
      // (see 'klasor-yerlesti').
      await _net.send(
        peer,
        [for (final rel in batch) _inside(f.path, rel)!],
        meta: {
          'senkron': f.id,
          'yollar': jsonEncode(batch),
          'surum': jsonEncode([for (final rel in batch) seenHere(rel)]),
        },
      );
    }
  }

  /// Files another own device sent: each to its place, a change made here
  /// and not yet alike kept under this device's name first.
  Future<void> _came(OfficeTransfer t) async {
    final f = folders[t.meta['senkron']];
    List<Object?> rels;
    try {
      rels = jsonDecode('${t.meta['yollar'] ?? '[]'}') as List<Object?>;
    } catch (_) {
      rels = const [];
    }
    List<Object?>? seen;
    try {
      final j = jsonDecode('${t.meta['surum'] ?? 'null'}');
      if (j is List && j.length == rels.length) seen = j;
    } catch (_) {}
    if (f == null || rels.length != t.files.length) {
      // No place for them: not left lying in the staging folder.
      for (final path in t.saved) {
        await File(path).delete().catchError((Object _) => File(path));
      }
      return;
    }
    final placed = <String, String>{};
    final base = _base[f.id] ??= {};
    final versions = _versions[f.id] ??= {};
    final me = _net.self?.deviceId ?? '';
    for (var i = 0; i < t.files.length && i < t.saved.length; i++) {
      final theirs = FileVersion.seenFrom(seen?[i]);
      final rel = '${rels[i]}';
      final target = _inside(f.path, rel);
      final came = File(t.saved[i]);
      if (target == null || await _throughLink(f.path, target)) {
        await came.delete().catchError((Object _) => came);
        continue;
      }
      final here = File(target);
      try {
        if (await here.exists()) {
          final sum = await OfficeTransfer.sha256Of(here);
          if (sum == t.files[i].sha256) {
            await came.delete().catchError((Object _) => came);
            base[rel] = sum;
            placed[rel] = sum;
            versions[rel] = (versions[rel] ?? const FileVersion(null, {}))
                .withSeen(theirs ?? const {}, sum);
            continue;
          }
          var mine = versions[rel] ?? const FileVersion(null, {});
          // Written here since it was last looked at.
          if (mine.hash != null && mine.hash != sum) {
            versions[rel] = mine = mine.changed(me, sum);
          }
          if (theirs != null && FileVersion.newer(mine.seen, theirs)) {
            // Changed here again while it was on its way: this one stays.
            await came.delete().catchError((Object _) => came);
            continue;
          }
          if (theirs == null && sum == base[rel]) {
            // An older Folio cannot say whether it knew of this one: kept
            // in the bin, should it not have.
            await _toBin(f, rel, copy: true);
          } else if (theirs == null || !FileVersion.newer(theirs, mine.seen)) {
            // Changed here too: kept, under this device's name.
            await here.rename(
              _copyName(target, _net.self?.device ?? 'bu cihaz'),
            );
          }
        }
        // Taken off here after what they sent: not brought back by it.
        if (theirs != null &&
            versions[rel]?.hash == null &&
            FileVersion.newer(versions[rel]?.seen ?? const {}, theirs) &&
            !await here.exists()) {
          await came.delete().catchError((Object _) => came);
          continue;
        }
        await here.parent.create(recursive: true);
        await _place(came, target);
      } catch (_) {
        // Not put in place (the one here held open, in Word): not said so,
        // and sent again next time; the batch's others go on.
        continue;
      }
      final sum = t.files[i].sha256;
      final kept = versions[rel] ?? const FileVersion(null, {});
      versions[rel] = theirs != null
          ? kept.withSeen(theirs, sum)
          : kept.changed(t.peer.deviceId, sum);
      base[rel] = sum;
      placed[rel] = sum;
      _removed[f.id]?.remove(rel);
    }
    await _save();
    notifyListeners();
    if (placed.isNotEmpty) {
      await _net.askOwn(
        t.peer.deviceId,
        'klasor-yerlesti',
        body: {'klasor': f.id, 'dosyalar': placed},
      );
    }
  }

  /// Moved in at once; from another disk, copied beside it first and then
  /// moved, so that a cut copy never stands for the file.
  static Future<void> _place(File came, String target) async {
    try {
      await came.rename(target);
      return;
    } on FileSystemException {
      // Another disk.
    }
    final part = File('$target.folio-parca');
    await came.copy(part.path);
    await part.rename(target);
    await came.delete();
  }

  /// Whether a folder between [folder] and [target] is a link: one that
  /// leads out of it would take a file elsewhere.
  static Future<bool> _throughLink(String folder, String target) async {
    var dir = p.dirname(target);
    while (p.isWithin(folder, dir)) {
      if (await FileSystemEntity.isLink(dir)) return true;
      dir = p.dirname(dir);
    }
    return FileSystemEntity.isLink(target);
  }

  /// What came and was never put in place, a day on.
  Future<void> _clearStaging() async {
    try {
      final staging = Directory(
        p.join((await _net.inbox()).path, '.folio-senkron'),
      );
      if (!await staging.exists()) return;
      final old = DateTime.now().subtract(const Duration(days: 1));
      await for (final e in staging.list()) {
        if (e is File && (await e.lastModified()).isBefore(old)) {
          await e.delete();
        }
      }
    } catch (_) {}
  }

  static String _copyName(String path, String device) {
    final ext = p.extension(path);
    final stem = p.withoutExtension(path);
    final who = _safeName(device);
    var name = '$stem ($who)$ext';
    for (var n = 2; File(name).existsSync(); n++) {
      name = '$stem ($who $n)$ext';
    }
    return name;
  }

  /// Whether [rel] went to the bin; with [copy] it stays in its place too.
  Future<bool> _toBin(SyncedFolder f, String rel, {bool copy = false}) async {
    final from = _inside(f.path, rel);
    if (from == null) return false;
    try {
      final now = DateTime.now();
      final day =
          '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}';
      final dir = Directory(
        p.join((await _bin()).path, day, _safeName(f.name)),
      );
      await dir.create(recursive: true);
      var to = p.join(dir.path, p.basename(from));
      for (var n = 2; await File(to).exists(); n++) {
        to = p.join(
          dir.path,
          '${p.basenameWithoutExtension(from)} ($n)${p.extension(from)}',
        );
      }
      if (copy) {
        await File(from).copy(to);
        return true;
      }
      try {
        await File(from).rename(to);
      } on FileSystemException {
        await File(from).copy(to);
        try {
          await File(from).delete();
        } catch (_) {
          // Still there: no copy of it left in the bin each time it is tried.
          try {
            await File(to).delete();
          } catch (_) {}
          rethrow;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// What went to the bin more than thirty days ago is gone.
  Future<void> _emptyBin() async {
    try {
      final bin = await _bin();
      if (!await bin.exists()) return;
      final old = DateTime.now().subtract(binLife);
      await for (final day in bin.list()) {
        final when = DateTime.tryParse(p.basename(day.path));
        if (day is Directory && when != null && when.isBefore(old)) {
          await day.delete(recursive: true);
        }
      }
    } catch (_) {}
  }

  /// Where the bin is, to open it.
  Future<String> binPath() async => (await _bin()).path;
}
