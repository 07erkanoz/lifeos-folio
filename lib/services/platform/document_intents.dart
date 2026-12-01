import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../live/live_links.dart';

/// Android's content URIs are copied byte-for-byte off the UI thread by the
/// native bridge. Cold and warm launches share one ordered delivery queue.
class DocumentIntents {
  static const channel = MethodChannel('lifeos_evrak/documents');
  final _paths = StreamController<List<String>>.broadcast();
  Stream<List<String>> get paths => _paths.stream;
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;

  /// Android's intents; on iOS the documents another app opens in Folio
  /// (ios/Runner/AppDelegate.swift, FolioDocuments); on a Mac those Finder
  /// opens in it (macos/Runner/AppDelegate.swift, OpenedDocuments).
  Future<void> start() async {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'openFiles') {
        _paths.add(List<String>.from(call.arguments as List));
      } else if (call.method == 'foldersChanged') {
        _changes.add(null);
      } else if (call.method == 'liveLink') {
        // An invitation's link the system handed to Folio (live_links.dart).
        LiveLinks.take('${call.arguments}');
      } else if (call.method == 'openError') {
        _paths.addError(call.arguments.toString());
      }
    });
    await channel.invokeMethod<void>('ready');
  }

  /// A folder to index, read where it is: on an iPhone kept open across
  /// runs by a bookmark (ios/Runner/AppDelegate.swift, FolioDocuments).
  static Future<String?> pickFolder() =>
      channel.invokeMethod<String>('pickFolder');

  /// Whether folders are chosen through this channel rather than the file
  /// picker, whose iPhone folders cannot be read once chosen.
  static bool get picksFolders => Platform.isAndroid || Platform.isIOS;

  /// Asks for a folder the gallery will read where it is, rather than copy.
  /// Falls back to a copied folder when the choice is somewhere the phone
  /// will not let the app read directly, such as a cloud provider.
  static Future<String?> pickPictureFolder() =>
      channel.invokeMethod<String>('pickPictureFolder');

  /// The phone's Download folder, read where it is (android MainActivity.kt).
  /// Android 11 and later keep it out of the folder picker, so the first time
  /// Android's settings open for all-files access; null while that is not
  /// granted. Android only.
  static Future<String?> downloadsFolder() =>
      channel.invokeMethod<String>('downloadsFolder');

  /// The microphone allowed, asking the lawyer the first time; true on a
  /// computer, which does not ask.
  static Future<bool> microphone() async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    return await channel.invokeMethod<bool>('microphone') ?? false;
  }

  /// The phone made ready to play a sound aloud: on an iPhone, even when
  /// set to silent, and not left recording.
  static Future<void> readyToPlay() async {
    if (Platform.isIOS) await channel.invokeMethod<void>('play');
  }

  /// Hands a HEIF photograph to the system decoder, writing a JPEG beside it.
  /// False when this platform has no decoder or the file cannot be read.
  static Future<bool> decodeHeif(String source, String target) async {
    if (!Platform.isAndroid) return false;
    final done = await channel.invokeMethod<bool>('decodeHeif', {
      'source': source,
      'target': target,
    });
    return done ?? false;
  }

  /// The phone's picture folders, after asking for permission to read them.
  /// Empty when the permission is refused, or when there are none.
  static Future<List<String>> pictureFolders() async {
    if (!Platform.isAndroid) return const [];
    final paths = await channel.invokeMethod<List<Object?>>('pictureFolders');
    return [for (final path in paths ?? const []) '$path'];
  }

  static Future<void> syncFolders(List<String> paths) async {
    if (Platform.isAndroid && paths.isNotEmpty) {
      await channel.invokeMethod<void>('syncFolders', paths);
    }
  }

  static Future<void> forgetFolder(String path) async {
    if (Platform.isAndroid || Platform.isIOS) {
      await channel.invokeMethod<void>('forgetFolder', path);
    }
  }

  Future<void> dispose() async {
    if (Platform.isAndroid || Platform.isIOS) {
      channel.setMethodCallHandler(null);
    }
    await _paths.close();
    await _changes.close();
  }
}
