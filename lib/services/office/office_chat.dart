import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../platform/app_directories.dart';
import '../../models/json_shape.dart';

/// What a talk is: between two, among some, or the managers' word to all.
enum ChatKind { private, group, broadcast }

enum AttachmentKind { file, image, voice }

String _newId() {
  final r = Random.secure();
  return [
    for (var i = 0; i < 8; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// A file with a message: its name, size and kind; [path] once it is here.
class ChatAttachment {
  const ChatAttachment({
    required this.name,
    required this.size,
    required this.kind,
    this.seconds,
  });
  final String name;
  final int size;
  final AttachmentKind kind;

  /// A voice message's length.
  final int? seconds;

  Map<String, Object?> toJson() => {
    'n': name,
    's': size,
    'k': kind.name,
    'sn': ?seconds,
  };
  static ChatAttachment? fromJson(Object? j) {
    if (j is! Map) return null;
    final n = j['n'], s = j['s'];
    if (n is! String || s is! int) return null;
    return ChatAttachment(
      name: p.basename(n.replaceAll('\\', '/')),
      size: s,
      kind: AttachmentKind.values.firstWhere(
        (k) => k.name == j['k'],
        orElse: () => AttachmentKind.file,
      ),
      seconds: j['sn'] is int ? j['sn'] as int : null,
    );
  }

  static AttachmentKind kindOf(String path) {
    final ext = p.extension(path).toLowerCase();
    if (const [
      '.png',
      '.jpg',
      '.jpeg',
      '.webp',
      '.gif',
      '.heic',
    ].contains(ext)) {
      return AttachmentKind.image;
    }
    return AttachmentKind.file;
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.by,
    required this.byName,
    required this.at,
    this.text = '',
    this.attachments = const [],
    this.signature = '',
    String? device,
    this.replaces,
    this.deleted = false,
  }) : device = device ?? by;
  final String id, by, byName, text;

  /// A correction of an earlier message of the same writer: [replaces] is
  /// its id, [text] its new words, or [deleted]. Messages are only ever
  /// added to a talk, never changed; a correction is a message of its own,
  /// signed like the rest, and only its writer's own is ever applied.
  final String? replaces;
  final bool deleted;

  bool get isCorrection => replaces != null;

  /// The device that wrote and signed it: one of [by]'s, the person's.
  final String device;
  final DateTime at;
  final List<ChatAttachment> attachments;

  /// Its writer's device's signature on [signedOf].
  final String signature;

  /// What its writer signs: the words, the files and the talk they are in.
  List<int> signedOf(String chatId) => utf8.encode(
    [
      // A correction signs what it corrects too; a message signs as before.
      if (replaces != null) ...[
        'folio-mesaj-duzeltme-1',
        replaces!,
        deleted ? 'sil' : 'duzelt',
      ] else
        'folio-mesaj-2',
      chatId,
      id,
      by,
      device,
      byName,
      '${at.millisecondsSinceEpoch}',
      text,
      for (final a in attachments)
        '${a.name}/${a.size}/${a.kind.name}/${a.seconds ?? ''}',
    ].join('\u0000'),
  );

  ChatMessage signed(String signature) => ChatMessage(
    id: id,
    by: by,
    byName: byName,
    at: at,
    text: text,
    attachments: attachments,
    signature: signature,
    device: device,
    replaces: replaces,
    deleted: deleted,
  );

  /// The same message with a correction applied: its new words, or none.
  ChatMessage corrected(ChatMessage c) => ChatMessage(
    id: id,
    by: by,
    byName: byName,
    at: at,
    text: c.deleted ? '' : c.text,
    attachments: c.deleted ? const [] : attachments,
    signature: signature,
    device: device,
    deleted: c.deleted,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kim': by,
    'ad': byName,
    'at': at.toUtc().toIso8601String(),
    if (text.isNotEmpty) 'metin': text,
    if (attachments.isNotEmpty)
      'ekler': [for (final a in attachments) a.toJson()],
    if (signature.isNotEmpty) 'imza': signature,
    if (device != by) 'cihaz': device,
    'yerine': ?replaces,
    if (deleted) 'silindi': true,
  };
  static ChatMessage? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['kim'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return ChatMessage(
      id: j['id'] as String,
      by: j['kim'] as String,
      byName: '${j['ad'] ?? ''}',
      at: at.toLocal(),
      text: '${j['metin'] ?? ''}',
      attachments: [
        for (final a in (jsonList(j['ekler']))) ?ChatAttachment.fromJson(a),
      ],
      signature: j['imza'] is String ? j['imza'] as String : '',
      device: j['cihaz'] is String ? j['cihaz'] as String : null,
      replaces: j['yerine'] is String ? j['yerine'] as String : null,
      deleted: j['silindi'] == true,
    );
  }
}

/// A talk among members of the office (docs/buro.md, Mesajlaşma).
class Chat {
  Chat({
    required this.id,
    required this.kind,
    required this.by,
    required this.members,
    this.name = '',
    List<ChatMessage>? messages,
  }) : messages = messages ?? [];

  final String id, by, name;
  final ChatKind kind;

  /// Device id → name; for a broadcast, the office as it was told it.
  final Map<String, String> members;
  final List<ChatMessage> messages;

  /// The talk as it reads: its messages in order, each with its writer's
  /// last correction applied; the corrections themselves not shown.
  List<ChatMessage> get ordered {
    final sorted = [...messages]..sort((a, b) => a.at.compareTo(b.at));
    final byId = {
      for (final m in sorted)
        if (!m.isCorrection) m.id: m,
    };
    final last = <String, ChatMessage>{};
    for (final c in sorted) {
      if (!c.isCorrection) continue;
      // Only the writer's own: no one corrects another's words.
      if (byId[c.replaces]?.by != c.by) continue;
      last[c.replaces!] = c;
    }
    return [
      for (final m in sorted)
        if (!m.isCorrection) last[m.id] == null ? m : m.corrected(last[m.id]!),
    ];
  }

  /// Whether a message was corrected after it was written.
  bool edited(String messageId) =>
      messages.any((c) => c.replaces == messageId && !c.deleted);

  ChatMessage? get last {
    final shown = ordered;
    return shown.isEmpty ? null : shown.last;
  }

  /// The other person's name for a private talk, else its own name.
  String titleFor(String me) => switch (kind) {
    ChatKind.private =>
      members.entries
          .firstWhere((e) => e.key != me, orElse: () => members.entries.first)
          .value,
    ChatKind.group => name.isEmpty ? members.values.join(', ') : name,
    ChatKind.broadcast => name.isEmpty ? 'Büro duyuruları' : name,
  };

  Map<String, Object?> toJson({Iterable<ChatMessage>? part}) => {
    'id': id,
    'tur': kind.name,
    'kim': by,
    'ad': name,
    'uyeler': members,
    'mesajlar': [for (final m in part ?? messages) m.toJson()],
  };

  static Chat? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['kim'] is! String) return null;
    final members = j['uyeler'];
    return Chat(
      id: j['id'] as String,
      kind: ChatKind.values.firstWhere(
        (k) => k.name == j['tur'],
        orElse: () => ChatKind.group,
      ),
      by: j['kim'] as String,
      name: '${j['ad'] ?? ''}',
      members: {
        if (members is Map)
          for (final e in members.entries) '${e.key}': '${e.value}',
      },
      messages: [
        for (final m in (jsonList(j['mesajlar']))) ?ChatMessage.fromJson(m),
      ],
    );
  }

  /// A private talk's id is the same on both sides, whoever starts it.
  static String privateId(String a, String b) =>
      'ozel-${([a, b]..sort()).join('-')}';

  static String newId() => _newId();
}

/// Of [messages], the newest that go in one message to another device: a
/// long talk whole would be longer than a line may be (OfficeLink.maxLine)
/// and nothing of it would come. At least one.
List<ChatMessage> chatPage(Iterable<ChatMessage> messages, {int? limit}) {
  final newest = messages.toList()..sort((a, b) => b.at.compareTo(a.at));
  final out = <ChatMessage>[];
  var size = 0;
  for (final m in newest) {
    size += utf8.encode(jsonEncode(m.toJson())).length + 1;
    if (out.isNotEmpty && size > (limit ?? chatPageBytes)) break;
    out.add(m);
  }
  return out.reversed.toList();
}

/// See [chatPage]; under half of what a line holds once sealed, the rest
/// for the ids the talk's messages are asked after by.
int chatPageBytes = 320 * 1024;

/// The talks this device is in, and where their files came to.
class OfficeChats {
  OfficeChats({Future<File> Function()? file}) : _file = file ?? _default;

  static Future<File> _default() async =>
      File(p.join((await folioSupportDirectory()).path, 'buro_mesajlar.json'));

  final Future<File> Function() _file;
  final _chats = <String, Chat>{};

  /// "message id/file name" → the file here.
  final _files = <String, String>{};

  /// Messages of this device's whose files have not yet reached a member:
  /// message id → device ids.
  final _pending = <String, Set<String>>{};

  /// Last read message time per talk, as older Folios counted the unread.
  final _read = <String, DateTime>{};

  /// Talk → the messages of others that came and were not seen yet. Not by
  /// their times: one written before the last read and come after it (its
  /// writer was away, or their clock is behind) is unread all the same.
  final _fresh = <String, Set<String>>{};
  bool _loaded = false;

  List<Chat> get all => _chats.values.toList()
    ..sort(
      (a, b) => (b.last?.at ?? DateTime(2000)).compareTo(
        a.last?.at ?? DateTime(2000),
      ),
    );
  Chat? of(String id) => _chats[id];
  String? fileOf(String messageId, String name) => _files['$messageId/$name'];
  Map<String, Set<String>> get pending => _pending;

  int unread(Chat c, String me) {
    final fresh = _fresh[c.id];
    if (fresh == null || fresh.isEmpty) return 0;
    return c.messages
        .where((m) => !m.isCorrection && m.by != me && fresh.contains(m.id))
        .length;
  }

  int unreadAll(String me) =>
      _chats.values.fold(0, (n, c) => n + unread(c, me));

  Future<void> markRead(Chat c) async {
    final last = c.last;
    if (last == null) return;
    _read[c.id] = last.at;
    _fresh.remove(c.id);
    await _save();
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final j = jsonDecode(await file.readAsString());
      if (j is! Map) return;
      for (final c in (jsonList(j['sohbetler']))) {
        final chat = Chat.fromJson(c);
        if (chat != null) _chats[chat.id] = chat;
      }
      (j['dosyalar'] as Map? ?? const {}).forEach(
        (k, v) => _files['$k'] = ownPath('$v'),
      );
      (j['bekleyen'] as Map? ?? const {}).forEach(
        (k, v) => _pending['$k'] = {for (final d in (v as List)) '$d'},
      );
      (j['okundu'] as Map? ?? const {}).forEach((k, v) {
        final at = DateTime.tryParse('$v');
        if (at != null) _read['$k'] = at;
      });
      final fresh = j['okunmamis'];
      if (fresh is Map) {
        fresh.forEach(
          (k, v) => _fresh['$k'] = {for (final m in v as List) '$m'},
        );
      } else {
        // Kept by an older Folio: what it counted unread, once.
        for (final c in _chats.values) {
          final seen = _read[c.id];
          _fresh[c.id] = {
            for (final m in c.messages)
              if (seen == null || m.at.isAfter(seen)) m.id,
          };
        }
      }
    } catch (_) {}
  }

  Future<void> _saving = Future.value();
  Future<void> _save() =>
      _saving = _saving.then((_) => _write()).catchError((Object _) {});

  Future<void> _write() async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final part = File('${file.path}.part');
    await part.writeAsString(
      jsonEncode({
        'sohbetler': [for (final c in _chats.values) c.toJson()],
        'dosyalar': _files,
        'bekleyen': {for (final e in _pending.entries) e.key: e.value.toList()},
        'okundu': {
          for (final e in _read.entries) e.key: e.value.toIso8601String(),
        },
        'okunmamis': {for (final e in _fresh.entries) e.key: e.value.toList()},
      }),
      flush: true,
    );
    await part.rename(file.path);
  }

  Future<void> put(Chat chat) async {
    _chats[chat.id] = chat;
    await _save();
  }

  /// [m] written in [chat], with where its [files] are here ("name" →
  /// path) and the devices they wait for, kept together in one write: a
  /// message never waits for a file it does not know the place of.
  Future<void> add(
    Chat chat,
    ChatMessage m, {
    Set<String> waiting = const {},
    Map<String, String> files = const {},
  }) async {
    chat.messages.add(m);
    for (final e in files.entries) {
      _files['${m.id}/${e.key}'] = e.value;
    }
    if (waiting.isNotEmpty) _pending[m.id] = {...waiting};
    await put(chat);
  }

  /// Whether [m]'s writer took it back in [chat].
  bool takenBack(Chat chat, ChatMessage m) =>
      chat.messages.any((c) => c.replaces == m.id && c.deleted && c.by == m.by);

  /// [messageId]'s files no longer to go anywhere.
  Future<void> dropPending(String messageId) async {
    if (_pending.remove(messageId) == null) return;
    await _save();
  }

  /// Nothing waits any more for [deviceId]: taken off the office.
  Future<void> dropPendingFor(String deviceId) async {
    var changed = false;
    for (final left in _pending.values) {
      if (left.remove(deviceId)) changed = true;
    }
    _pending.removeWhere((_, left) => left.isEmpty);
    if (changed) await _save();
  }

  Future<void> fileCame(String messageId, String name, String path) async {
    _files['$messageId/$name'] = path;
    await _save();
  }

  Future<void> delivered(String messageId, String deviceId) async {
    final left = _pending[messageId];
    if (left == null) return;
    left.remove(deviceId);
    if (left.isEmpty) _pending.remove(messageId);
    await _save();
  }

  /// Takes a talk as another member has it: its messages that its members
  /// wrote, from [from] who must be one of them; a broadcast's only from
  /// those [mayBroadcast] allows. True when anything was new.
  Future<bool> merge(
    Chat theirs, {
    required String from,
    required bool Function(String deviceId) mayBroadcast,
    void Function(ChatMessage message)? added,
    Future<bool> Function(String chatId, ChatMessage message)? authentic,
    String? me,
  }) async {
    Future<bool> real(ChatMessage m) async =>
        authentic == null || await authentic(theirs.id, m);
    final mine = _chats[theirs.id];
    // A talk is of the kind it was made: what its members say is checked
    // by the talk kept here, never by what another says it is.
    if (mine != null && mine.kind != theirs.kind) return false;
    final members = mine?.members ?? theirs.members;
    if (theirs.kind != ChatKind.broadcast && !members.containsKey(from)) {
      return false;
    }
    bool allowed(ChatMessage m) => theirs.kind == ChatKind.broadcast
        ? mayBroadcast(m.by)
        : members.containsKey(m.by);
    if (mine == null) {
      if (theirs.kind == ChatKind.broadcast && !mayBroadcast(theirs.by)) {
        return false;
      }
      // A talk new here must be one this device is in, and a private one
      // the very talk of its two: else one could set up another's private
      // talk with themself in it, and hear what is said there.
      // A private talk's id is only ever a private talk's.
      if ((theirs.id.startsWith('ozel-')) !=
          (theirs.kind == ChatKind.private)) {
        return false;
      }
      if (me != null && theirs.kind != ChatKind.broadcast) {
        final ids = theirs.members.keys.toList();
        if (!theirs.members.containsKey(me)) return false;
        if (theirs.kind == ChatKind.private &&
            (ids.length != 2 || theirs.id != Chat.privateId(ids[0], ids[1]))) {
          return false;
        }
      }
      final kept = Chat.fromJson(theirs.toJson())!..messages.clear();
      for (final m in theirs.messages.where(allowed)) {
        if (await real(m)) kept.messages.add(m);
      }
      _fresh[kept.id] = {for (final m in kept.messages) m.id};
      await put(kept);
      kept.messages.forEach(added ?? (_) {});
      return true;
    }
    final seen = {for (final m in mine.messages) m.id};
    var changed = false;
    for (final m in theirs.messages) {
      if (seen.contains(m.id) || !allowed(m) || !await real(m)) continue;
      mine.messages.add(m);
      (_fresh[mine.id] ??= {}).add(m.id);
      added?.call(m);
      changed = true;
    }
    if (changed) await put(mine);
    return changed;
  }
}
