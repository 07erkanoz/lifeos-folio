import 'dart:convert';
import 'dart:io';

import 'atomic_file.dart';

/// A list kept in a JSON file that more than one Folio window changes: the
/// main window, each editor window and each preview window are processes of
/// their own, each with the list in memory (lib/services/platform/
/// editor_window.dart).
///
/// A change is made to the file as it is on disk at that moment, read under
/// a claim the other windows wait on, and written whole: what another
/// window added, renamed or counted meanwhile stays. Written whole means a
/// window never reads half a file another one is writing.
///
/// A file that cannot be read is copied aside (kaliplar.json.bozuk) before
/// anything is written over it.
class SharedListFile<T> {
  SharedListFile(this.file, {required this.decode, required this.encode});

  final File file;
  final T? Function(Map<String, Object?> row) decode;
  final Map<String, Object?> Function(T item) encode;

  /// Changes made in this window, one after another.
  Future<void> _writing = Future.value();

  /// The file as this window last read or wrote it.
  (DateTime, int)? _seen;

  /// A store that never reaches the disk (tests).
  bool get inMemory => file.path.isEmpty;

  Future<(DateTime, int)?> _stamp() async {
    try {
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.notFound) return null;
      return (stat.modified, stat.size);
    } on FileSystemException {
      return null;
    }
  }

  /// Whether the file changed since this window last read or wrote it:
  /// another window wrote it, or Senkron brought another device's copy.
  Future<bool> stale() async => !inMemory && await _stamp() != _seen;

  /// The list on disk; empty when there is no file, or none that can be
  /// read.
  Future<List<T>> read() async {
    if (inMemory) return [];
    final stamp = await _stamp();
    if (stamp == null) {
      _seen = null;
      return [];
    }
    final String text;
    try {
      text = await file.readAsString();
    } on FileSystemException {
      return [];
    }
    _seen = stamp;
    try {
      final rows = jsonDecode(text);
      if (rows is! List) throw const FormatException('Liste değil');
      return [
        for (final row in rows)
          if (row is Map) ?decode(row.cast<String, Object?>()),
      ];
    } on FormatException {
      await _keepAside(text);
      return [];
    }
  }

  /// [text], which could not be read, kept beside the file under a name of
  /// its own, once: the next write replaces the file.
  Future<void> _keepAside(String text) async {
    var aside = File('${file.path}.bozuk');
    for (var n = 2; await aside.exists(); n++) {
      try {
        if (await aside.readAsString() == text) return;
      } on FileSystemException {
        // Unreadable too: another name.
      }
      aside = File('${file.path}.bozuk-$n');
    }
    try {
      await aside.writeAsString(text, flush: true);
    } on FileSystemException {
      // Nowhere to keep it: the file itself is still there until written.
    }
  }

  /// [change] made to the list as it is on disk now ([current] when there
  /// is no disk), and the list written; answers the list as written.
  Future<List<T>> change(
    List<T> current,
    List<T> Function(List<T> fresh) change,
  ) {
    if (inMemory) return Future.value(change([...current]));
    final run = _writing.then((_) => _change(change));
    _writing = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<List<T>> _change(List<T> Function(List<T> fresh) change) async {
    final claim = await lockBeside(file);
    try {
      final changed = change(await read());
      await replaceFileIfChanged(
        file,
        utf8.encode(jsonEncode([for (final item in changed) encode(item)])),
      );
      _seen = await _stamp();
      return changed;
    } finally {
      try {
        await claim?.close();
      } catch (_) {}
    }
  }
}
