import 'dart:io';

/// Takes a test's folder off. A device just closed may still be writing its
/// last file into it: then it is tried again, for five seconds at most.
Future<void> clear(Directory dir) async {
  for (var i = 0; ; i++) {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (i == 50) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
