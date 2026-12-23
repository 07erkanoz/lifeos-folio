import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bonsoir/bonsoir.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../editor/lawyer_profile.dart';
import '../platform/app_directories.dart';
import '../sync/sync_caps.dart';
import 'office_channel.dart';
import 'office_chat.dart';
import 'office_firewall.dart';
import 'office_identity.dart';
import 'office_known.dart';
import 'office_ledger.dart';
import 'office_link.dart';
import 'office_pairing.dart';
import 'office_peer.dart';
import 'office_task.dart';
import 'task_package.dart';
import 'office_transfer.dart';
import '../sync/remote_log.dart';
import '../live/live_remote.dart' show RelayWire;

/// The office's network (docs/buro.md): this Folio announced on the local
/// network, and the other Folios found there, under their people.
///
/// Nothing is announced until the user joins: an announcement carries the
/// lawyer's name, and a café's network is not an office's. Once joined,
/// Folio joins again at each start until the user leaves.
/// Apart from that, a Folio that may be invited to a live document (on
/// unless turned off, Ayarlar ▸ Editör) is announced by the lawyer's name
/// for that alone, that a Folio sharing one finds it to invite.
class OfficeNetwork extends ChangeNotifier {
  OfficeNetwork({
    Future<File> Function()? settings,
    KnownDevices? known,
    OfficeLedger? ledger,
    OfficeTasks? tasks,
    OfficeChats? chats,
    TaskPackages? packages,
    this.platformName,
  }) : _settingsFile = settings ?? _defaultSettings,
       _known = known ?? KnownDevices(),
       ledger = ledger ?? OfficeLedger(),
       tasks = tasks ?? OfficeTasks(),
       chats = chats ?? OfficeChats(),
       packages = packages ?? TaskPackages() {
    ownParts[devicesPart] = OwnPart(
      export: _exportOwnDevices,
      merge: _mergeOwnDevices,
    );
  }

  /// The person's own devices each knows, given to the others as they keep
  /// alike: two that never met on one network (home and office) learn of
  /// each other by a third (the phone), and reach each other over the
  /// relay. Only over a channel the person's key vouched for, and only
  /// devices of that key; one forgotten here is not let back in by it.
  static const devicesPart = 'cihazlar';

  Future<Object?> _exportOwnDevices() async {
    final self = _self, identity = _identity;
    if (self == null || identity == null) return const [];
    Map<String, Object?> one(
      String id,
      String key,
      String name,
      String device,
      OfficePlatform platform,
    ) => {'id': id, 'dk': key, 'n': name, 'c': device, 'p': platform.name};
    return [
      one(
        identity.deviceId,
        base64Encode(identity.devicePublic.bytes),
        self.name,
        self.device,
        self.platform,
      ),
      for (final d in ownKnown)
        if (d.publicKey.isNotEmpty)
          one(d.deviceId, d.publicKey, d.name, d.device, d.platform),
    ];
  }

  Future<bool> _mergeOwnDevices(Object? theirs) async {
    final identity = _identity;
    if (identity == null || theirs is! List) return false;
    var added = false;
    for (final one in theirs.take(64)) {
      if (one is! Map) continue;
      final id = one['id'], key = one['dk'];
      if (id is! String || key is! String) continue;
      if (id == identity.deviceId || _knownDevices.containsKey(id)) continue;
      List<int> bytes;
      try {
        bytes = base64Decode(key);
      } catch (_) {
        continue;
      }
      // Its id is its key's: no one puts another's name to a key.
      if (bytes.length != 32 || OfficeIdentity.idOf(bytes) != id) continue;
      String text(String k) {
        final v = '${one[k] ?? ''}'.trim();
        return v.length > 80 ? v.substring(0, 80) : v;
      }

      final took = await _known.rememberUnlessForgotten(
        KnownDevice(
          deviceId: id,
          userId: identity.userId,
          publicKey: key,
          name: text('n'),
          device: text('c'),
          platform: OfficePlatform.values.firstWhere(
            (p) => p.name == one['p'],
            orElse: () => OfficePlatform.other,
          ),
          knownAt: DateTime.now(),
          code: '',
        ),
      );
      added = added || took;
    }
    if (added) {
      await _loadKnown();
      notifyListeners();
    }
    return added;
  }

  /// Task cases on their way, and those that came (docs/buro.md, Görev).
  final TaskPackages packages;

  /// The talks this device is in (docs/buro.md, Mesajlaşma).
  final OfficeChats chats;

  /// The tasks this device gives or was given.
  final OfficeTasks tasks;

  /// The office this device belongs to, if it does (docs/buro.md, Büro
  /// yönetimi).
  final OfficeLedger ledger;

  static OfficeNetwork? _instance;
  static OfficeNetwork get instance => _instance ??= OfficeNetwork();

  /// For tests: the platform the device says it is.
  final String? platformName;
  final Future<File> Function() _settingsFile;

  static Future<File> _defaultSettings() async =>
      File(p.join((await folioSupportDirectory()).path, 'buro.json'));

  OfficeIdentity? _identity;
  OfficePeer? _self;
  ServerSocket? _server;
  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;
  final _peers = <String, OfficePeer>{};
  final KnownDevices _known;
  Map<String, KnownDevice> _knownDevices = const {};

  /// Files a known device offers: the user is asked wherever they are.
  final incomingOffer = ValueNotifier<OfficeTransfer?>(null);

  /// This run's transfers, the newest first.
  final transfers = <OfficeTransfer>[];

  /// Offers taken before, going on from where they stopped when made again.
  final _accepted = <String>{};

  /// Where what comes is put; for tests, a folder of their own.
  Future<Directory> Function() inbox = _defaultInbox;

  static Future<Directory> _defaultInbox() async {
    final base = Platform.isAndroid || Platform.isIOS
        ? await getApplicationDocumentsDirectory()
        : await getDownloadsDirectory() ??
              await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'Folio Gelenler'));
    await dir.create(recursive: true);
    return dir;
  }

  /// Whom a document can go to from its page: the office's members, then
  /// this person's own devices that are not members; empty when there is
  /// no one, and the page shows no "Gönder".
  List<SendTarget> get sendTargets {
    if (_self == null) return const [];
    final out = <SendTarget>[
      for (final m in ledger.people)
        if (m.deviceId != me)
          SendTarget(
            deviceId: m.deviceId,
            name: m.name,
            detail: m.role.label,
            member: true,
            online: _peers[m.deviceId]?.online ?? false,
          ),
    ];
    // The person's own devices in the office (their phone joined with
    // them) are still theirs to send to: only this one is left out.
    final taken = {_self!.deviceId, for (final t in out) t.deviceId};
    final mine = _identity?.userId;
    final own = <String, String>{
      for (final d in _knownDevices.values)
        if (d.userId == mine) d.deviceId: d.device,
      for (final peer in _peers.values)
        if (peer.online && peer.userId == mine) peer.deviceId: peer.device,
    };
    for (final e in own.entries) {
      if (!taken.add(e.key)) continue;
      out.add(
        SendTarget(
          deviceId: e.key,
          name: 'Kendi cihazım',
          detail: e.value,
          member: false,
          online: _peers[e.key]?.online ?? false,
          remote: ownRelay != null,
        ),
      );
    }
    return out;
  }

  /// Sends a document from its page: to a member in their private talk,
  /// so it waits for them when they are away; to an own device directly,
  /// which must be on the network. Why not, when it cannot be.
  Future<String?> sendTo(
    SendTarget to,
    List<String> paths, {
    String text = '',
  }) async {
    if (to.member) {
      final chat = await privateChat(to.deviceId);
      if (chat == null) return 'Bu kişiyle konuşma açılamadı.';
      return post(chat, text: text, files: paths);
    }
    final peer = _peers[to.deviceId];
    if (peer == null || !peer.online) {
      // One of the person's own devices elsewhere: over the relay.
      if (ownRelay != null && ownKnown.any((d) => d.deviceId == to.deviceId)) {
        return sendOwnRemote(to.deviceId, paths, note: text);
      }
      return 'Bu cihaz şu an ağda değil. Açık olduğunda yeniden deneyin.';
    }
    final t = await send(peer, paths, note: text);
    return t == null ? 'Cihaza ulaşılamadı.' : null;
  }

  /// The relay's room where [deviceId], one of the person's own devices,
  /// waits for this one (OwnRemote); null when it cannot be reached.
  Future<OfficeWire?> Function(String deviceId)? ownRelay;

  /// What may go to the person's own devices over the relay at once: a
  /// document or a few, not an archive (the relay's quota is low).
  static const relayMostBytes = 10 * 1024 * 1024;

  /// The questions one own device may ask another over the relay: the
  /// sessions, the cases' lists, the clients' files. Not UYAP's documents
  /// in bulk, nor a folder's files: those wait for one network.
  static const relayKinds = {
    'oturum-ver',
    'oturum-al',
    'jeton-tazele',
    'uyap-is',
    'uyap-al',
    'muvekkil-ek',
  };

  /// The parts of a relay question not answered over the relay: each
  /// case's list of documents as an older Folio asks for them, unpacked
  /// and a few to an answer, the day's quota in half an hour. Packed
  /// (`kayit-paket`) all of them are a tenth of it.
  static const relayHeavy = {'uyap-al|kayitlar'};

  /// A channel to [deviceId], one of the person's own devices, over the
  /// relay; null when it is not there or not the person's.
  Future<OfficeChannel?> _ownRelayChannel(String deviceId) async {
    final identity = _identity, relay = ownRelay;
    if (identity == null || relay == null) return null;
    final trusted = await _trusted(deviceId);
    if (trusted == null || trusted.userId != identity.userId) return null;
    final wire = await relay(deviceId);
    if (wire == null) return null;
    try {
      final ch = await OfficeChannel.openOver(
        link: wire,
        identity: identity,
        peer: trusted,
      );
      if (!ch.vouched) {
        await ch.close();
        return null;
      }
      return ch;
    } catch (_) {
      await wire.close();
      return null;
    }
  }

  /// [paths] to [deviceId], one of the person's own devices elsewhere,
  /// over the relay: [relayMostBytes] at most. Why not, when it cannot.
  Future<String?> sendOwnRemote(
    String deviceId,
    List<String> paths, {
    String note = '',
  }) async {
    final identity = _identity;
    final known = await _trusted(deviceId);
    if (identity == null || known == null) return 'Cihaza ulaşılamadı.';
    var size = 0;
    for (final path in paths) {
      size += await File(path).length();
    }
    if (size > relayMostBytes) {
      unawaited(RemoteLog.note('gönder: ${size ~/ 1024} KB, 10 MB’ı aşıyor'));
      return 'Cihazınız başka bir ağda; uzaktan en çok 10 MB gönderilebilir. '
          'Aynı ağdayken yeniden deneyin.';
    }
    unawaited(
      RemoteLog.note(
        'gönder ${RemoteLog.short(deviceId)}: ${paths.length} dosya, '
        '${size ~/ 1024} KB',
      ),
    );
    final t = await OfficeTransfer.send(
      identity: identity,
      peer: known,
      paths: paths,
      note: note,
      onEnd: _ended,
      connect: () async {
        final ch = await _ownRelayChannel(deviceId);
        if (ch == null) {
          unawaited(
            RemoteLog.note(
              'gönder ${RemoteLog.short(deviceId)}: cihaza ulaşılamadı',
            ),
          );
          throw const OfficeChannelException(
            'Cihazınıza uzaktan ulaşılamadı; Folio açık olmayabilir.',
          );
        }
        return ch;
      },
    );
    _added(t);
    void ended() {
      if (!t.finished) return;
      t.removeListener(ended);
      unawaited(
        RemoteLog.note(
          'gönder ${RemoteLog.short(deviceId)}: ${t.state.name}'
          '${t.reason == null ? '' : ' (${t.reason})'}',
        ),
      );
    }

    t.addListener(ended);
    // The device reached or not, said now: not "sending" to no one.
    for (var i = 0; i < 200 && t.state == TransferState.connecting; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (t.state == TransferState.failed) {
      return t.reason ?? 'Cihazınıza uzaktan ulaşılamadı.';
    }
    return null;
  }

  /// Sends [paths] to a known device on the network; null when it is not
  /// both known and on the network now.
  Future<OfficeTransfer?> send(
    OfficePeer to,
    List<String> paths, {
    String note = '',
    String? id,
    Map<String, Object?> meta = const {},
  }) async {
    final identity = _identity;
    final known = await _trustedFor(_peers[to.deviceId] ?? to);
    final seen = _peers[to.deviceId] ?? to;
    final host = seen.host;
    if (identity == null || known == null || host == null || seen.port == 0) {
      return null;
    }
    final t = await OfficeTransfer.send(
      identity: identity,
      peer: known,
      host: host,
      port: seen.port,
      paths: paths,
      note: note,
      id: id,
      meta: meta,
      onEnd: _ended,
    );
    _added(t);
    return t;
  }

  /// Sends a cut-off transfer again: what came of it is not sent twice.
  Future<OfficeTransfer?> retry(OfficeTransfer t) async {
    final to = _peers[t.peer.deviceId];
    if (!t.outgoing || to == null) return null;
    // A talk's file only to one still of the talk, of a message not taken
    // back.
    final chat = chats.of('${t.meta['sohbet'] ?? ''}');
    if (t.meta['sohbet'] is String) {
      final msg = chat?.messages
          .where((m) => m.id == t.meta['mesaj'])
          .firstOrNull;
      if (chat == null ||
          msg == null ||
          chats.takenBack(chat, msg) ||
          !_mayHear(chat, to.deviceId)) {
        return null;
      }
    }
    transfers.remove(t);
    // With what it was for: a message's file is still that message's.
    return send(to, t.paths, note: t.note, id: t.id, meta: t.meta);
  }

  void _added(OfficeTransfer t) {
    transfers.insert(0, t);
    t.addListener(notifyListeners);
    notifyListeners();
  }

  /// A folder's files another own device sent came whole (see FolderSync).
  void Function(OfficeTransfer t)? onOwnFiles;

  /// Files another own device sent for a part of Senkron other than the
  /// folders, by what the part names them (meta "senkron"): UYAP's
  /// documents, say.
  final ownFiles = <String, Future<void> Function(OfficeTransfer t)>{};

  /// Files that came whole on their own, not with a message, a task or a
  /// folder kept alike: in the inbox, for the user to be told where.
  final arrived = ValueNotifier<OfficeTransfer?>(null);

  void _ended(OfficeTransfer t) {
    unawaited(_log(t));
    if (!t.outgoing &&
        t.state == TransferState.done &&
        t.meta['senkron'] is String) {
      final part = ownFiles[t.meta['senkron']];
      if (part != null) {
        unawaited(part(t));
      } else {
        onOwnFiles?.call(t);
      }
    }
    if (t.state == TransferState.done) unawaited(_metOwnDevice(t.talkedTo));
    if (!t.outgoing &&
        t.state == TransferState.done &&
        t.saved.isNotEmpty &&
        !t.meta.containsKey('sohbet') &&
        !t.meta.containsKey('gorev') &&
        !t.meta.containsKey('senkron')) {
      arrived.value = t;
    }
    final taskId = t.meta['gorev'], caseKey = t.meta['dosya'];
    if (taskId is String &&
        caseKey is String &&
        t.state == TransferState.done) {
      if (t.outgoing) {
        packages.pending.remove('$taskId|$caseKey|${t.peer.deviceId}');
        packages.delivered.add('$taskId|$caseKey|${t.peer.deviceId}');
        unawaited(packages.save());
      } else {
        unawaited(
          packages.came(taskId, caseKey, t.saved).then((_) async {
            await packageCame?.call(taskId, caseKey, t.saved);
            // Kept as a case of this device's too: its page opens here.
            final task = tasks.all.where((x) => x.id == taskId).firstOrNull;
            await packages
                .received(taskId, caseKey)
                ?.adopt(
                  task: task?.title ?? '',
                  from: task?.byName ?? '',
                  fromDevice: t.peer.deviceId,
                  fromPerson: ledger.personOf(t.peer.deviceId),
                );
            notifyListeners();
          }),
        );
      }
    }
    final message = t.meta['mesaj'];
    if (message is String && t.state == TransferState.done) {
      if (t.outgoing) {
        unawaited(chats.delivered(message, t.peer.deviceId));
      } else {
        // A message's files come from its own device alone (_sendPending),
        // by the names and sizes it gives: no other member puts a file of
        // theirs behind it.
        final said = chats
            .of('${t.meta['sohbet']}')
            ?.messages
            .where((m) => m.id == message)
            .firstOrNull;
        for (var i = 0; i < t.saved.length && i < t.files.length; i++) {
          if (said != null) {
            final name = t.files[i].name;
            final a = said.attachments.where((a) => a.name == name).firstOrNull;
            if (said.device != t.peer.deviceId ||
                a == null ||
                a.size != t.files[i].size) {
              continue;
            }
          }
          unawaited(chats.fileCame(message, t.files[i].name, t.saved[i]));
        }
      }
    }
    notifyListeners();
  }

  Future<File> _logFile() async =>
      File(p.join((await _settingsFile()).parent.path, 'buro_aktarimlar.json'));

  /// The transfers' record: who sent what to whom, when, and how it ended.
  // One write at a time, and whole: Gelenler reads it as it is written.
  Future<void> _logging = Future.value();

  Future<void> _log(OfficeTransfer t) => _logging = _logging.then((_) async {
    try {
      final file = await _logFile();
      var list = <Object?>[];
      if (await file.exists()) {
        final old = jsonDecode(await file.readAsString());
        if (old is List) list = old;
      }
      list.insert(0, recordOf(t));
      if (list.length > 500) list = list.sublist(0, 500);
      final part = File('${file.path}.part');
      await part.writeAsString(jsonEncode(list), flush: true);
      await part.rename(file.path);
    } catch (_) {}
  });

  /// [t] as the transfers' record keeps it; a file with a message has the
  /// message's words for its note.
  Map<String, Object?> recordOf(OfficeTransfer t) {
    final j = t.toJson();
    final chat = chats.of('${t.meta['sohbet'] ?? ''}');
    if (t.note.isEmpty && chat != null) {
      final m = chat.messages.where((m) => m.id == t.meta['mesaj']).firstOrNull;
      if (m != null && m.text.isNotEmpty) j['not'] = m.text;
    }
    // A task's case: by the task's title.
    final task = tasks.of('${t.meta['gorev'] ?? ''}');
    if (task != null) j['gorevAdi'] = task.title;
    return j;
  }

  /// The transfers' record, the newest first (see [recordOf]).
  Future<List<Map<String, Object?>>> transferLog() async {
    try {
      final file = await _logFile();
      if (!await file.exists()) return const [];
      final list = jsonDecode(await file.readAsString());
      return [
        if (list is List)
          for (final e in list)
            if (e is Map) e.cast<String, Object?>(),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// A device that asked to know this one: shown wherever the user is.
  final incoming = ValueNotifier<OfficePairing?>(null);
  OfficePairing? _pairing;

  bool _joined = false, _starting = false;
  String? _error;

  /// Whether this Folio is announced and looking.
  bool get joined => _joined;
  bool get starting => _starting;

  /// What went wrong the last time it tried to join; null when nothing.
  String? get error => _error;

  /// This device, as the others see it; null before it has joined.
  OfficePeer? get self => _self;

  /// The person's key's short name on this device; null before the keys
  /// are read.
  String? get myUserId => _identity?.userId;

  /// A name for [label] only the person's own devices can make: keyed by
  /// the person's private key, which only their own devices hold. The
  /// relay's rooms and quota are named so, that no one else may find a
  /// room to block, nor spend another's quota. Null before the keys are
  /// read.
  Future<String?> ownTag(String label) async {
    final identity = _identity;
    if (identity == null) return null;
    final key = await identity.userSeed();
    final mac = Hmac(sha256, [...utf8.encode('folio-kendi-uzak-1'), ...key]);
    return base64Url
        .encode(mac.convert(utf8.encode(label)).bytes)
        .substring(0, 43);
  }

  /// Whether the keys outlive this run (see [OfficeIdentity.kept]).
  bool get kept => _identity?.kept ?? true;

  /// The people on the network with their devices, this user's first; a
  /// known device that is not on it now is there too, as closed.
  List<OfficePerson> get people {
    final self = _self;
    if (self == null) return const [];
    return groupPeople([
      // Another's device that keeps only its own alike says no name: it is
      // on no one's list but its owner's.
      for (final p in _peers.values)
        // Named only to be invited to a live document: not the office's.
        if ((p.name.isNotEmpty && p.office) ||
            p.userId == _identity?.userId ||
            _knownDevices.containsKey(p.deviceId))
          p,
      for (final d in _knownDevices.values)
        if (!_peers.containsKey(d.deviceId)) d.asAbsent(null),
    ], self: self);
  }

  /// The devices this one knows, the newest first.
  List<KnownDevice> get known =>
      _knownDevices.values.toList()
        ..sort((a, b) => b.knownAt.compareTo(a.knownAt));

  bool isKnown(String deviceId) => _knownDevices.containsKey(deviceId);

  QrInvite? _invite;

  /// The pairing a phone began by reading this screen's QR.
  final qrPairing = ValueNotifier<OfficePairing?>(null);

  /// "Telefonumu ekle": a new QR for this device, the last one void.
  Future<QrInvite?> inviteByQr({@visibleForTesting List<String>? at}) async {
    final self = _self, server = _server;
    if (self == null || server == null) return null;
    final hosts = at ?? await _addresses();
    if (hosts.isEmpty) return null;
    qrPairing.value = null;
    final invite = _invite = QrInvite.create(
      hosts: hosts,
      port: server.port,
      deviceId: self.deviceId,
      // Read on a phone on another network, it comes over the relay.
      code: ownRelay != null ? QrInvite.newCode() : null,
    );
    if (invite.remote) unawaited(_waitByCode(invite));
    return invite;
  }

  /// The code this device shows for one of the person's devices elsewhere
  /// to type, while it holds (QrInvite.remoteLife); null when none.
  final remoteInvite = ValueNotifier<QrInvite?>(null);

  /// The pairing a device elsewhere began by typing [remoteInvite]'s code.
  final remotePairing = ValueNotifier<OfficePairing?>(null);

  /// "Uzaktaki cihazımı ekle": a new code, the last one void at once (its
  /// room let go of). This device waits for it on the relay while Folio is
  /// open and it holds.
  Future<QrInvite?> inviteRemote() async {
    if (_self == null || _identity == null) return null;
    cancelRemoteInvite();
    remotePairing.value = null;
    final invite = remoteInvite.value = QrInvite.remoteCode();
    unawaited(_waitByCode(invite));
    return invite;
  }

  /// The code shown withdrawn: no one may type it any more.
  void cancelRemoteInvite() {
    remoteInvite.value = null;
    final wire = _codeWire;
    _codeWire = null;
    unawaited(wire?.close());
  }

  RelayWire? _codeWire;

  /// A pairing over the relay going on, from before it reaches the relay
  /// until the person's key went over: one at a time.
  bool _remoteBusy = false;

  bool get _pairingBusy =>
      _remoteBusy || (_pairing != null && !_pairing!.finished);

  /// Whether [invite] is still the one waited for.
  bool _stillWaited(QrInvite invite) =>
      invite.valid &&
      (identical(remoteInvite.value, invite) || identical(_invite, invite));

  void _invalidate(QrInvite invite) {
    if (identical(remoteInvite.value, invite)) remoteInvite.value = null;
    if (identical(_invite, invite)) _invite = null;
  }

  /// Waits on the relay, in the code's room, for the device that types
  /// [invite]'s code: opened again as the relay lets each go (a room
  /// waits a quarter of an hour, and is for one who joins), until the code
  /// is used, withdrawn or old. A room shut soon after it opened is waited
  /// for again later and later (the relay or the way to it failing).
  /// Someone in the room without the code is turned away by the pairing;
  /// five such and the code is void.
  Future<void> _waitByCode(QrInvite invite) async {
    final room = QrInvite.roomOf(invite.code!);
    final random = Random();
    var pause = const Duration(seconds: 5), wrong = 0;
    Future<void> rest() async {
      final jitter = Duration(milliseconds: random.nextInt(2000));
      await Future<void>.delayed(pause + jitter);
      pause = pause * 2 > const Duration(minutes: 5)
          ? const Duration(minutes: 5)
          : pause * 2;
    }

    while (_stillWaited(invite)) {
      final opened = DateTime.now();
      RelayWire wire;
      try {
        wire = await RelayWire.connect(room, 'paylasan');
      } catch (_) {
        await rest();
        continue;
      }
      if (!_stillWaited(invite)) {
        await wire.close();
        return;
      }
      if (identical(remoteInvite.value, invite)) _codeWire = wire;
      // The relay says when one joins; what it says first comes next.
      final came = await wire.next(const Duration(minutes: 16));
      final first = came?['t'] == 'katilan'
          ? await wire.next(const Duration(seconds: 30))
          : null;
      if (!_stillWaited(invite)) {
        // Withdrawn or renewed while it waited: not answered.
        await wire.close();
        return;
      }
      if (first == null) {
        await wire.close();
        if (DateTime.now().difference(opened) < const Duration(minutes: 1)) {
          await rest();
        } else {
          pause = const Duration(seconds: 5);
        }
        continue;
      }
      final pairing = _answerByCode(wire, first, invite);
      if (pairing == null) {
        await wire.close();
        if (++wrong >= 5) return _invalidate(invite);
        await rest();
        continue;
      }
      final done = await _finished(pairing);
      if (done) {
        // A code is good for one device.
        _invalidate(invite);
        await _unifyOver(wire, pairing);
        return;
      }
      _remoteBusy = false;
      await wire.close();
      if (++wrong >= 5) return _invalidate(invite);
      await rest();
    }
  }

  /// The pairing a device in the code's room began, if what it said first
  /// is one; null when it is not, or another pairing is going on.
  OfficePairing? _answerByCode(
    RelayWire wire,
    Map<String, Object?> first,
    QrInvite invite,
  ) {
    final identity = _identity, self = _self;
    if (identity == null || self == null) return null;
    if (first['t'] != 'pair' || first['davet'] == null) return null;
    if (first['misafir'] == true) return null;
    if (_pairingBusy) {
      wire.send({'t': 'busy'});
      return null;
    }
    _remoteBusy = true;
    final pairing = OfficePairing.answer(
      link: wire,
      first: first,
      identity: identity,
      self: self,
      onKnown: _pairedNow,
      invite: invite,
      keepLink: true,
    );
    _pairing = pairing;
    _watchPairing(pairing);
    if (pairing.finished) return pairing;
    if (identical(_invite, invite)) {
      qrPairing.value = pairing;
    } else {
      remotePairing.value = pairing;
    }
    return pairing;
  }

  /// "Kodu gir": knows the device elsewhere that shows [code], over the
  /// relay. Null when the code is not one, or no device waits for it.
  Future<OfficePairing?> pairByCode(String code) async {
    final normal = QrInvite.normalCode(code);
    if (normal == null) return null;
    return _pairOver(QrInvite.remoteCode(code: normal));
  }

  Future<OfficePairing?> _pairOver(QrInvite invite) async {
    final identity = _identity, self = _self;
    if (identity == null || self == null || !invite.remote) return null;
    if (_pairingBusy) return null;
    // Taken before the first wait: two at once do not both begin.
    _remoteBusy = true;
    RelayWire wire;
    try {
      wire = await RelayWire.connect(QrInvite.roomOf(invite.code!), 'katilan');
    } catch (_) {
      _remoteBusy = false;
      return null;
    }
    // The relay shuts at once a room no one waits in.
    await wire.settled();
    if (wire.closed || wire.closeCode != null) {
      _remoteBusy = false;
      await wire.close();
      return null;
    }
    final pairing = _pairing = OfficePairing.startOver(
      wire: wire,
      identity: identity,
      self: self,
      onKnown: _pairedNow,
      invite: invite,
    );
    _watchPairing(pairing);
    unawaited(
      _finished(pairing).then((done) async {
        if (done) {
          await _unifyOver(wire, pairing);
        } else {
          _remoteBusy = false;
          await wire.close();
        }
      }),
    );
    return pairing;
  }

  /// Whether [pairing] ended known.
  static Future<bool> _finished(OfficePairing pairing) {
    if (pairing.finished) {
      return Future.value(pairing.state == PairingState.done);
    }
    final ended = Completer<bool>();
    void moved() {
      if (!pairing.finished) return;
      pairing.removeListener(moved);
      ended.complete(pairing.state == PairingState.done);
    }

    pairing.addListener(moved);
    return ended.future;
  }

  /// After two of a person's devices knew each other over the relay: the
  /// person's key given over the same line, sealed, by the one that keeps
  /// it (as _unify does on the network), and taken by the other, who says
  /// so once it is kept. Told on the pairing ([OfficePairing.keyed]).
  Future<void> _unifyOver(RelayWire wire, OfficePairing pairing) async {
    var ok = false;
    try {
      final identity = _identity, other = pairing.other;
      if (identity == null || other == null || !pairing.bothMine) return;
      if (other.userId == identity.userId) {
        ok = true;
        return;
      }
      final keep = pairing.member != pairing.theirMember
          ? pairing.member
          : pairing.ownCount != pairing.theirOwnCount
          ? pairing.ownCount > pairing.theirOwnCount
          : identity.userId.compareTo(other.userId) < 0;
      if (keep) {
        final trusted = await _trusted(other.deviceId);
        if (trusted == null) return;
        final ch = await OfficeChannel.openOver(
          link: wire,
          identity: identity,
          peer: trusted,
        );
        final said = _next(ch);
        await ch.send({
          't': 'kullanici',
          'tohum': base64Encode(await identity.userSeed()),
        });
        final back = await said.within(const Duration(seconds: 20));
        if (back?['t'] != 'kullanici-tamam') return;
        // Counted as this person's only once it took the key.
        await _knownNow(
          KnownDevice(
            deviceId: trusted.deviceId,
            userId: identity.userId,
            publicKey: trusted.publicKey,
            name: trusted.name,
            device: trusted.device,
            platform: trusted.platform,
            knownAt: trusted.knownAt,
            code: trusted.code,
          ),
        );
        ok = true;
        await ch.close();
      } else {
        final hello = await wire.next(const Duration(seconds: 30));
        if (hello == null || hello['t'] != 'hello') return;
        await _talk(wire, hello, identity);
        // _talk shuts the channel once the key is taken.
        await wire.done.timeout(const Duration(seconds: 25), onTimeout: () {});
        ok = _identity?.userId == other.userId;
      }
    } catch (_) {
    } finally {
      _remoteBusy = false;
      pairing.markKeyed(ok);
      await wire.close();
    }
  }

  static Future<List<String>> _addresses() async {
    try {
      return [
        for (final i in await NetworkInterface.list(
          type: InternetAddressType.IPv4,
        ))
          for (final a in i.addresses)
            if (!a.isLoopback && !a.isLinkLocal) a.address,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// "QR okut": knows the computer whose QR the phone read, at the first of
  /// its addresses that answers; null when none does.
  Future<OfficePairing?> pairByQr(QrInvite invite) async {
    final identity = _identity, self = _self;
    if (identity == null || self == null) return null;
    if (_pairingBusy) return null;
    String? host;
    for (final h in invite.hosts) {
      try {
        final probe = await Socket.connect(
          h,
          invite.port,
          timeout: const Duration(seconds: 3),
        );
        probe.destroy();
        host = h;
        localNetworkDenied.value = false;
        break;
      } catch (e) {
        _heardRefusal(e);
      }
    }
    // On no network of the computer's: over the relay, by the QR's code.
    if (host == null) return invite.remote ? _pairOver(invite) : null;
    // Another begun while the addresses were tried.
    if (_pairingBusy) return null;
    final pairing = _pairing = OfficePairing.start(
      identity: identity,
      self: self,
      peer: OfficePeer(
        deviceId: invite.deviceId,
        userId: '',
        name: '',
        device: '',
        platform: OfficePlatform.other,
        host: host,
        port: invite.port,
      ),
      onKnown: _pairedNow,
      invite: invite,
    );
    _watchPairing(pairing);
    return pairing;
  }

  /// What one person's own devices keep alike (docs/buro.md, Senkron), by
  /// name: the agenda, the sessions. Given only over a channel the
  /// person's key vouched for.
  final ownParts = <String, OwnPart>{};

  /// Told of each task's case that came whole here, after it is kept: an
  /// older Folio's notes taken out of it (R7).
  Future<void> Function(String task, String caseKey, List<String> saved)?
  packageCame;

  /// A task's case's files made fit to go, just before they do: an older
  /// Folio's details made without the agenda's notes (R7). False keeps
  /// them back.
  Future<bool> Function(List<String> paths, String caseKey)? prepareTaskFiles;

  /// What the office's members keep alike, by name, each part on only
  /// where its user turned it on (the clients). What goes is made for the
  /// member it goes to; what comes is told who sent it.
  final officeParts = <String, OfficePart>{};

  /// What each device said it can do (SyncCaps), by device: learned from
  /// its Senkron and office messages, over the channel its key vouched
  /// for. A device not heard from yet is taken to have nothing.
  final peerCaps = <String, Set<String>>{};

  /// The parts not kept alike with a device for a capability it lacks,
  /// by device, and the capabilities each lacks: what the Senkron page
  /// says of it.
  final stoppedParts = <String, Map<String, Set<String>>>{};

  /// Whether [part] may go to and come from [deviceId], by what it said in
  /// this exchange ([said]), not by what it said before; noted in
  /// [stoppedParts] either way. A Folio that gives no protocol of this one
  /// is sent and taken no part whose format needs anything (R0).
  bool _partWith(String deviceId, String part, SyncSaid said) {
    final needs = SyncCaps.needs(part);
    final lacking = needs.isEmpty
        ? const <String>{}
        : said.protocol < SyncCaps.protocol
        ? needs
        : needs.difference(said.caps);
    final stopped = stoppedParts.putIfAbsent(deviceId, () => {});
    if (lacking.isEmpty) {
      stopped.remove(part);
      return true;
    }
    stopped[part] = lacking;
    return false;
  }

  /// For tests: a Folio from before capabilities, as it was: it says
  /// nothing of itself, sends every part at once, takes whatever comes and
  /// knows no second step.
  @visibleForTesting
  bool actsOldForTesting = false;

  Map<String, Object?> get _said =>
      actsOldForTesting ? const {} : SyncCaps.said;

  /// What [m] says its sender can do, kept for the Senkron page; the
  /// exchange decides by what it returns.
  SyncSaid _heard(String deviceId, Map<Object?, Object?> m) {
    final said = SyncCaps.of(m);
    peerCaps[deviceId] = said.caps;
    return said;
  }

  /// The next message on [ch], listened for from now: a broadcast stream
  /// gives none to who was not listening.
  static _Next _next(OfficeChannel ch) => _Next(ch.messages);

  /// Whether this device's person sees the clients' money: alone, with no
  /// office, always; in one, a manager or one a manager let.
  /// An office whose ledger is here and this device is not of (met to send
  /// files) is no office of its: its own clients' money is its own.
  bool get seesMoney => !ledger.isOf(me) || ledger.seesMoney(me);

  /// Whether [deviceId]'s person sees it.
  bool seesMoneyOf(String deviceId) => ledger.seesMoney(deviceId);

  /// The office parts made alike with [peer], both ways.
  Future<void> _syncOfficeParts(OfficePeer peer) async {
    if (officeParts.isEmpty || ledger.member(peer.deviceId) == null) return;
    final identity = _identity, host = peer.host;
    final trusted = await _trustedFor(peer);
    if (identity == null || host == null || trusted == null) return;
    for (final e in officeParts.entries.toList()) {
      try {
        final ch = await OfficeChannel.open(
          identity: identity,
          peer: trusted,
          host: host,
          port: peer.port,
        );
        // Shut however it ends: a reply that never came or a send that
        // failed would otherwise leave the socket open. A part whose
        // format needs something of the other, or too large for one
        // message, goes in a second step, once the other has said in this
        // exchange that it has what it needs (R0, R10).
        try {
          unawaited(_metOwn(ch));
          final old = actsOldForTesting;
          final plain = SyncCaps.needs(e.key).isEmpty;
          final mine = old || plain
              ? await e.value.export(peer.deviceId)
              : null;
          final fits =
              mine == null || jsonEncode(mine).length <= pieceSize || old;
          final reply = _next(ch);
          await ch.send({
            't': 'buro-parca',
            ..._said,
            'ad': e.key,
            'veri': fits ? mine : null,
          });
          final m = await reply.within(const Duration(seconds: 20));
          // Only the answer to this part's: of its kind, and of this part
          // where it says.
          if (m == null ||
              m['t'] != 'buro-parca' ||
              (m['ad'] != null && m['ad'] != e.key)) {
            continue;
          }
          final said = _heard(peer.deviceId, m);
          final may = old || _partWith(peer.deviceId, e.key, said);
          final theirs = await _officeLoad(ch, m);
          if (may &&
              theirs != null &&
              await e.value.merge(theirs, peer.deviceId)) {
            notifyListeners();
          }
          if (!old && said.protocol >= SyncCaps.protocol) {
            final later = !may
                ? null
                : !plain
                ? await e.value.export(peer.deviceId)
                : fits
                ? null
                : mine;
            final second = await _sendPacked(
              ch,
              {'t': 'buro-parca-ek', 'ad': e.key},
              'veriPaket',
              _pack({'veri': later}),
              canSplit: _splits(said),
            );
            await second.then.within(const Duration(seconds: 40));
          }
        } finally {
          await ch.close();
        }
      } catch (_) {}
    }
  }

  /// An office part's load in [m]: as it is (`veri`), or packed, whole or
  /// in pieces (`veriPaket`).
  Future<Object?> _officeLoad(OfficeChannel ch, Map<String, Object?> m) async {
    if (!m.containsKey('veriPaket')) return m['veri'];
    final packed = await _receivePacked(ch, m, 'veriPaket');
    final load = _unpack(packed);
    return load is Map ? load['veri'] : null;
  }

  /// Channels kept open for a kind ("canli": a document shared live): the
  /// first word names the kind, and the channel is the handler's until
  /// either side closes it. [own] whether the asker proved itself one of
  /// this person's devices, [member] whether it is the office's.
  final streams =
      <
        String,
        Future<void> Function(
          OfficeChannel channel,
          Map<String, Object?> first, {
          required bool own,
          required bool member,
          required bool guest,
        })
      >{};

  /// A channel to [deviceId] kept open for [kind], [body] its first word:
  /// to one of the person's own devices, or with [office] to a member of
  /// the office. Null when it cannot be reached or is not who it must be.
  Future<OfficeChannel?> openStream(
    String deviceId,
    String kind, {
    Map<String, Object?> body = const {},
    bool office = false,
    bool guest = false,
    bool known = false,
  }) async {
    final identity = _identity, peer = _peers[deviceId];
    final host = peer?.host;
    if (identity == null || peer == null || host == null || !peer.online) {
      // A live document to one of the person's own devices on another
      // network: over the relay, its key's proof as on the network.
      if (kind == 'canli' && !office && !guest && !known) {
        return _ownRelayStream(deviceId, kind, body);
      }
      return null;
    }
    // A guest only as a guest: the channel it may have and no other.
    // Known by a code alone: a live document, which it is asked about.
    final trusted = guest
        ? (isGuestOnly(deviceId) ? _guests[deviceId] : null)
        : known
        ? (kind == 'canli' ? _knownDevices[deviceId] : null)
        : office
        ? await _trusted(deviceId)
        : await _trustedFor(peer);
    if (trusted == null) return null;
    if (office && ledger.member(deviceId) == null) return null;
    try {
      final ch = await OfficeChannel.open(
        identity: identity,
        peer: trusted,
        host: host,
        port: peer.port,
      );
      if (!office && !guest && !known && !ch.vouched) {
        await ch.close();
        return null;
      }
      if (guest) _guestChannel(deviceId, ch);
      await ch.send({...body, 't': 'akis', 'tur': kind});
      return ch;
    } catch (_) {
      return null;
    }
  }

  /// [openStream] to one of the person's own devices over the relay.
  Future<OfficeChannel?> _ownRelayStream(
    String deviceId,
    String kind,
    Map<String, Object?> body,
  ) async {
    if (ownRelay == null || !ownKnown.any((d) => d.deviceId == deviceId)) {
      return null;
    }
    final ch = await _ownRelayChannel(deviceId);
    if (ch == null) {
      unawaited(
        RemoteLog.note('akış ${RemoteLog.short(deviceId)}: ulaşılamadı'),
      );
      return null;
    }
    try {
      await ch.send({...body, 't': 'akis', 'tur': kind});
      unawaited(RemoteLog.note('akış ${RemoteLog.short(deviceId)}: $kind'));
      return ch;
    } catch (_) {
      await ch.close();
      return null;
    }
  }

  /// What this device answers one of the person's own devices asking, by
  /// kind: its answer, and what to do with the asker's last word, null when
  /// it says none.
  final ownAnswers =
      <
        String,
        Future<
          (
            Map<String, Object?>,
            Future<void> Function(Map<String, Object?>? word)?,
          )
        >
        Function(Map<String, Object?> asked)
      >{};

  /// Another own device takes this one into its office as its person's:
  /// signed only while this one is of no other office.
  Future<(Map<String, Object?>, Future<void> Function(Map<String, Object?>?)?)>
  _consent(Map<String, Object?> asked) async {
    final identity = _identity, office = asked['buro'], person = asked['kisi'];
    if (identity == null ||
        office is! String ||
        person is! String ||
        (ledger.exists && ledger.officeId != office) ||
        ledger.member(identity.deviceId) != null) {
      return (<String, Object?>{'ret': true}, null);
    }
    return (
      <String, Object?>{
        'onay': await identity.signAsDevice(
          OfficeLedger.consentOf(office, person, identity.deviceId),
        ),
        'uc': await identity.userCertificate(),
      },
      null,
    );
  }

  /// Asks one of the person's own devices [kind]; [then] says the last
  /// word from its answer. Null when it is not on the network, not proved
  /// the person's own, or did not answer.
  /// What this device answers an office member asking, by kind: the
  /// answer for the member whose device is given; null for none.
  final officeAnswers =
      <
        String,
        Future<Map<String, Object?>?> Function(
          Map<String, Object?> asked,
          String fromDevice,
        )
      >{};

  /// Asks [deviceId], an office member's, a question of [kind]; its
  /// answer, null when it has none or cannot be reached.
  Future<Map<String, Object?>?> askOffice(
    String deviceId,
    String kind, {
    Map<String, Object?> body = const {},
  }) async {
    final identity = _identity, peer = _peers[deviceId];
    final host = peer?.host;
    if (identity == null || peer == null || host == null) return null;
    if (ledger.member(deviceId) == null) return null;
    final trusted = await _trustedFor(peer);
    if (trusted == null) return null;
    try {
      final ch = await OfficeChannel.open(
        identity: identity,
        peer: trusted,
        host: host,
        port: peer.port,
      );
      try {
        final reply = ch.messages.first.timeout(const Duration(seconds: 30))
          ..ignore();
        await ch.send({...body, 't': 'buro-sor', 'tur': kind});
        final answer = await reply;
        return answer['yok'] == true ? null : answer;
      } finally {
        await ch.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>?> askOwn(
    String deviceId,
    String kind, {
    Map<String, Object?> body = const {},
    Future<Map<String, Object?>?> Function(Map<String, Object?> answer)? then,
  }) async {
    final identity = _identity, peer = _peers[deviceId];
    final host = peer?.host;
    if (identity == null) return null;
    if (peer == null || host == null || !peer.online) {
      // Elsewhere: over the relay, the light questions only.
      if (!relayKinds.contains(kind)) return null;
      final ch = await _ownRelayChannel(deviceId);
      if (ch == null) return null;
      return _askOver(ch, kind, body, then);
    }
    final trusted = await _trustedFor(peer);
    if (trusted == null) return null;
    try {
      return await _askOver(
        await OfficeChannel.open(
          identity: identity,
          peer: trusted,
          host: host,
          port: peer.port,
        ),
        kind,
        body,
        then,
      );
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>?> _askOver(
    OfficeChannel ch,
    String kind,
    Map<String, Object?> body,
    Future<Map<String, Object?>?> Function(Map<String, Object?> answer)? then,
  ) async {
    try {
      try {
        if (!ch.vouched) return null;
        final reply = ch.messages.first.timeout(const Duration(seconds: 30))
          ..ignore();
        await ch.send({...body, 't': 'kendi', 'tur': kind});
        final answer = await reply;
        if (answer['yok'] == true) return null;
        final word = then == null ? null : await then(answer);
        if (word != null) {
          await ch.send(word);
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        return answer;
      } finally {
        await ch.close();
      }
    } catch (_) {
      return null;
    }
  }

  /// When each of the person's own devices was last made alike with this.
  final synced = <String, DateTime>{};

  final _ownLast = <String, DateTime>{};
  Timer? _ownSoon;

  /// This person's other devices this one knows as theirs, the newest
  /// first.
  List<KnownDevice> get ownKnown => [
    for (final d in known)
      if (d.userId == _identity?.userId && d.deviceId != _self?.deviceId) d,
  ];

  bool isOnline(String deviceId) => _peers[deviceId]?.online ?? false;

  /// [deviceId] as it last announced itself on the network, if it did.
  OfficePeer? announced(String deviceId) => _peers[deviceId];

  /// The person's own devices on the network now, as they say.
  List<OfficePeer> get ownOnline => [
    for (final p in _peers.values)
      if (p.online &&
          p.host != null &&
          p.userId == _identity?.userId &&
          p.deviceId != _self?.deviceId &&
          !_forgotten.contains(p.deviceId))
        p,
  ];

  /// Something kept alike changed here: told to the person's other devices
  /// within a few seconds, a burst of changes once.
  void ownChanged() {
    _ownSoon?.cancel();
    _ownSoon = Timer(const Duration(seconds: 3), () => unawaited(syncOwn()));
  }

  Timer? _officeSoon;

  /// Something an office part holds changed here: sent to the office's
  /// members on the network a moment later.
  void officeChanged() {
    if (officeParts.isEmpty) return;
    _officeSoon?.cancel();
    _officeSoon = Timer(
      const Duration(seconds: 3),
      () => unawaited(syncOffice()),
    );
  }

  /// The office parts made alike with each member on the network.
  Future<void> syncOffice() async {
    for (final peer in _peers.values.toList()) {
      // One not on the network now is met when it comes back: tried now,
      // each part waited for to the end, it held the others behind it.
      if (!peer.online || peer.host == null || !isTrusted(peer.deviceId)) {
        continue;
      }
      await _syncOfficeParts(peer);
    }
  }

  /// "Şimdi eşitle": with each of the person's own devices on the network,
  /// those not heard announced tried first where they were last reached.
  Future<void> syncOwn() async {
    await _reachOwn();
    for (final peer in ownOnline) {
      await _syncOwnWith(peer, now: true);
    }
  }

  /// Own devices reached at their kept address rather than heard announced.
  final _byAddress = <String>{};

  /// Where each device was last reached (KnownDevices.places).
  Map<String, ({String host, int port})> _places = {};

  /// [deviceId], one of the person's own, reached at [host]:[port]: kept,
  /// that it is met there again should the network not announce it.
  Future<void> _rememberPlace(String deviceId, String host, int port) async {
    // A link-local address is good only on the interface it was heard on.
    if (port <= 0 || host.toLowerCase().startsWith('fe80')) return;
    final before = _places[deviceId];
    if (before?.host == host && before?.port == port) return;
    _places[deviceId] = (host: host, port: port);
    await _known.place(deviceId, host, port);
  }

  bool _reaching = false;

  /// The person's own devices the network does not announce, tried where
  /// they were last reached (_places): one that answers is taken as found,
  /// and brought up to date as one heard; one reached so before and not
  /// answering now is gone. Discovery (mDNS) alone left a phone and its
  /// computer strangers wherever multicast does not carry, and Senkron did
  /// nothing at all.
  Future<void> _reachOwn() async {
    if (!_joined || _identity == null || _reaching) return;
    _reaching = true;
    try {
      for (final d in ownKnown) {
        if (_forgotten.contains(d.deviceId)) continue;
        final heard = _peers[d.deviceId];
        final byAddress = _byAddress.contains(d.deviceId);
        if (heard != null && heard.online && !byAddress) continue;
        // Said gone by the network a moment ago: believed for a while.
        final gone = heard?.lastSeen;
        if (heard != null &&
            !heard.online &&
            gone != null &&
            DateTime.now().difference(gone) < const Duration(minutes: 2)) {
          continue;
        }
        final at = _places[d.deviceId];
        if (at == null) continue;
        if (await _answers(at.host, at.port)) {
          if (byAddress && heard != null && heard.online) continue;
          _byAddress.add(d.deviceId);
          _found(
            OfficePeer(
              deviceId: d.deviceId,
              userId: d.userId,
              name: d.name,
              device: d.device,
              platform: d.platform,
              host: at.host,
              port: at.port,
            ),
          );
        } else if (_byAddress.remove(d.deviceId)) {
          _lost(d.deviceId);
        }
      }
    } catch (_) {
    } finally {
      _reaching = false;
    }
  }

  /// Whether something listens at [host]:[port], within a few seconds.
  static Future<bool> _answers(String host, int port) async {
    try {
      final probe = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 3),
      );
      probe.destroy();
      localNetworkDenied.value = false;
      return true;
    } catch (e) {
      _heardRefusal(e);
      return false;
    }
  }

  /// On a Mac (macOS 15 and later) or an iPhone whose "Yerel Ağ" permission
  /// was not given to Folio: no device on the network can be reached, and
  /// only the person can allow it, in the system's settings.
  static final localNetworkDenied = ValueNotifier<bool>(false);

  /// A connection to a device on the network refused by the system itself:
  /// on Apple's systems "No route to host" (EHOSTUNREACH, 65) is what a
  /// missing local network permission looks like.
  static void _heardRefusal(Object e) {
    if (!(Platform.isMacOS || Platform.isIOS)) return;
    if (e is SocketException && e.osError?.errorCode == 65) {
      localNetworkDenied.value = true;
    }
  }

  /// Now and then, while Folio is open: own devices reached by address
  /// are kept alike as a heard one is when it comes back, since no
  /// announcement says when they do.
  Future<void> _keepOwnByAddress() async {
    await _reachOwn();
    for (final id in _byAddress.toList()) {
      final peer = _peers[id];
      final last = _ownLast[id];
      if (peer == null || !peer.online) continue;
      if (last != null &&
          DateTime.now().difference(last) < const Duration(minutes: 2)) {
        continue;
      }
      await _syncOwnWith(peer);
    }
  }

  /// What is kept alike, packed: an agenda's JSON is mostly the same words.
  static String _pack(Map<String, Object?> parts) =>
      base64Encode(gzip.encode(utf8.encode(jsonEncode(parts))));

  static Object? _unpack(Object? packed) {
    if (packed is! String) return null;
    try {
      // Only ever from the person's own devices, by proof (see vouched).
      return jsonDecode(utf8.decode(gzip.decode(base64Decode(packed))));
    } catch (_) {
      return null;
    }
  }

  /// The largest piece of a packed load sent in one message: well under
  /// [OfficeLink.maxLine] once sealed (docs/senkron-plan.md R10).
  @visibleForTesting
  static int pieceSize = 512 * 1024;

  /// [packed] sent under [key] with [head]: whole when it fits, else in
  /// pieces, each after the other side asked for it, so that none comes
  /// before it is listened for. Split only when [canSplit] (the other said
  /// [SyncCaps.split] in this exchange); a load too large for one message
  /// and not to be split is not sent, and false is given. The message
  /// that follows the load is listened for before its last piece goes:
  /// [then].
  Future<({bool sent, _Next then})> _sendPacked(
    OfficeChannel ch,
    Map<String, Object?> head,
    String key,
    String packed, {
    required bool canSplit,
  }) async {
    if (packed.length <= pieceSize) {
      final then = _next(ch);
      await ch.send({...head, key: packed});
      return (sent: true, then: then);
    }
    if (!canSplit) {
      final then = _next(ch);
      await ch.send({...head, key: _pack(const {}), 'ertelendi': true});
      return (sent: false, then: then);
    }
    final pieces = [
      for (var i = 0; i < packed.length; i += pieceSize)
        packed.substring(
          i,
          i + pieceSize > packed.length ? packed.length : i + pieceSize,
        ),
    ];
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    var then = _next(ch);
    await ch.send({
      ...head,
      'bolum': {'kimlik': id, 'toplam': pieces.length},
      key: pieces.first,
    });
    for (var i = 1; i < pieces.length; i++) {
      final asked = await then.within(const Duration(seconds: 30));
      if (asked == null ||
          asked['t'] != 'bolum-iste' ||
          asked['kimlik'] != id ||
          asked['sira'] != i) {
        return (sent: false, then: _Next.none());
      }
      then = _next(ch);
      await ch.send({'t': 'bolum', 'kimlik': id, 'sira': i, 'veri': pieces[i]});
    }
    return (sent: true, then: then);
  }

  /// The load under [key] of [first], the message that began it: whole, or
  /// its pieces asked for one by one and joined. Null when a piece did not
  /// come; nothing of it is to be taken then.
  Future<String?> _receivePacked(
    OfficeChannel ch,
    Map<String, Object?> first,
    String key,
  ) async {
    final head = first['bolum'];
    final firstPiece = first[key];
    if (firstPiece is! String) return null;
    if (head is! Map) return firstPiece;
    final id = head['kimlik'], total = head['toplam'];
    if (id is! String || total is! int || total < 1 || total > 4096) {
      return null;
    }
    final out = StringBuffer(firstPiece);
    for (var i = 1; i < total; i++) {
      final piece = _next(ch);
      await ch.send({'t': 'bolum-iste', 'kimlik': id, 'sira': i});
      final m = await piece.within(const Duration(seconds: 30));
      if (m == null ||
          m['t'] != 'bolum' ||
          m['kimlik'] != id ||
          m['sira'] != i ||
          m['veri'] is! String) {
        return null;
      }
      out.write(m['veri'] as String);
    }
    return out.toString();
  }

  /// Whether [said] lets a load be sent to it in pieces.
  bool _splits(SyncSaid said) =>
      !actsOldForTesting &&
      said.protocol >= SyncCaps.protocol &&
      said.caps.contains(SyncCaps.split);

  /// Something came from another own device and changed here: told on to
  /// the others (A→B→C), only when it did, so that nothing goes round.
  void _cameChanged(bool changed) {
    if (changed) ownChanged();
  }

  /// The own parts that may go to [to], by what it said in this exchange
  /// ([said]). [plain]: only those whose format needs nothing of the other
  /// (true), only those that do (false), all (null). What needs something
  /// goes only once [to] has said, in the same exchange, that it has it
  /// (see [_syncOwnWith]).
  Future<Map<String, Object?>> _ownParts(
    String to,
    SyncSaid said, {
    bool? plain,
    Set<String>? failed,
  }) async => {
    for (final e in ownParts.entries)
      if (actsOldForTesting ||
          (plain == null || SyncCaps.needs(e.key).isEmpty == plain) &&
              _partWith(to, e.key, said))
        e.key: await e.value.export().then<Object?>(
          (v) => v,
          onError: (Object error) {
            _partFailed(to, e.key, 'verilemedi', error, failed);
            return null;
          },
        ),
  };

  /// What [theirs] brings of each part, taken here; true when anything
  /// changed.
  Future<bool> _ownCame(
    Object? theirs,
    String from,
    SyncSaid said, {
    Set<String>? failed,
  }) async {
    if (theirs is! Map) return false;
    var changed = false;
    for (final e in ownParts.entries) {
      if (!theirs.containsKey(e.key)) continue;
      // Not taken from a device whose Folio lacks what its format needs.
      if (!actsOldForTesting && !_partWith(from, e.key, said)) continue;
      _ownMerging.add((part: e.key, done: false));
      try {
        if (await e.value.merge(theirs[e.key])) changed = true;
      } catch (error) {
        _partFailed(from, e.key, 'alınamadı', error, failed);
      }
      _ownMerging.add((part: e.key, done: true));
    }
    return changed;
  }

  /// Own device → the parts the last Senkron with it could not take or
  /// give: it is not said to be alike while there are any.
  final failedParts = <String, Set<String>>{};

  void _partFailed(
    String device,
    String part,
    String how,
    Object error,
    Set<String>? failed,
  ) {
    failed?.add(part);
    if (kDebugMode) debugPrint('Senkron: $part $how: $error');
    // The kind of error alone: its words may hold what is kept.
    unawaited(
      RemoteLog.note(
        'eşitleme ${RemoteLog.short(device)}: $part $how '
        '(${error.runtimeType})',
      ),
    );
  }

  /// Every step came and went with [device]: alike, but for [failed].
  void _keptAlike(String device, Set<String> failed) {
    if (failed.isEmpty) {
      failedParts.remove(device);
      synced[device] = DateTime.now();
    } else {
      failedParts[device] = failed;
    }
    notifyListeners();
  }

  final _ownMerging = StreamController<({String part, bool done})>.broadcast();

  /// Each part another own device sent, as it is taken in here and when
  /// it is: what a first sync shows as it goes.
  Stream<({String part, bool done})> get ownMerging => _ownMerging.stream;

  /// The Senkron going on with each own device: one at a time with each,
  /// another asked meanwhile waits for it rather than racing it.
  final _owning = <String, Future<void>>{};

  Future<void> _syncOwnWith(OfficePeer peer, {bool now = false}) {
    final going = _owning[peer.deviceId];
    if (going != null) return going;
    late final Future<void> run;
    run = _syncOwnOnce(peer, now: now).whenComplete(() {
      if (identical(_owning[peer.deviceId], run)) {
        _owning.remove(peer.deviceId);
      }
    });
    return _owning[peer.deviceId] = run;
  }

  Future<void> _syncOwnOnce(OfficePeer peer, {bool now = false}) async {
    final identity = _identity, host = peer.host;
    if (identity == null || host == null || ownParts.isEmpty) return;
    // Seen again and again on the network: not every time.
    final last = _ownLast[peer.deviceId];
    if (!now &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _ownLast[peer.deviceId] = DateTime.now();
    final trusted = await _trustedFor(peer);
    if (trusted == null) return;
    try {
      final ch = await OfficeChannel.open(
        identity: identity,
        peer: trusted,
        host: host,
        port: peer.port,
      );
      await _syncOwnOver(ch, peer.deviceId);
    } catch (_) {}
  }

  /// One Senkron exchange with one of the person's own devices over [ch],
  /// whichever way it was reached (the network, or the relay); [ch] closed
  /// after it. True when every part came and went.
  Future<bool> _syncOwnOver(OfficeChannel ch, String deviceId) async {
    if (_forgotten.contains(deviceId)) {
      await ch.close();
      return false;
    }
    final peer = (deviceId: deviceId);
    // Two steps (docs/senkron-plan.md R0, R10): what needs nothing of
    // the other goes first, with what this Folio can do; what needs
    // something goes only after the other has said, in this exchange,
    // that it has it, and with it what was too large for the first
    // message (not to be split before the other says it can join). A
    // Folio from before capabilities says nothing and is sent no second
    // step. Kept alike only when every step came.
    var whole = false;
    var changed = false;
    final failed = <String>{};
    // Where a keeping alike stopped, for uzak-senkron.log.
    void why(String s) =>
        unawaited(RemoteLog.note('eşitleme ${RemoteLog.short(deviceId)}: $s'));
    try {
      unawaited(_metOwn(ch));
      if (!ch.vouched) {
        why('kimlik doğrulanmadı');
        return false;
      }
      final old = actsOldForTesting;
      final plain = await _ownParts(
        peer.deviceId,
        SyncCaps.nothing,
        plain: true,
        failed: failed,
      );
      final first = await _sendPacked(
        ch,
        {'t': 'senkron', ..._said},
        'parcalar',
        _pack(plain),
        canSplit: false,
      );
      final m = await first.then.within(const Duration(seconds: 20));
      if (m == null || m['t'] != 'senkron') {
        why(
          m == null ? 'yanıt gelmedi (20 sn)' : 'beklenmeyen yanıt ${m['t']}',
        );
        return false;
      }
      final said = _heard(peer.deviceId, m);
      final theirs = await _receivePacked(ch, m, 'parcalar');
      if (theirs == null) {
        why('karşının parçaları alınamadı');
        return false;
      }
      changed = await _ownCame(
        _unpack(theirs),
        peer.deviceId,
        said,
        failed: failed,
      );
      whole = first.sent;
      if (!old && said.protocol >= SyncCaps.protocol) {
        final more = await _ownParts(
          peer.deviceId,
          said,
          plain: false,
          failed: failed,
        );
        // What did not fit the first message goes now.
        if (!first.sent) more.addAll(plain);
        final second = await _sendPacked(
          ch,
          {'t': 'senkron-ek'},
          'parcalar',
          _pack(more),
          canSplit: _splits(said),
        );
        final ack = await second.then.within(const Duration(seconds: 40));
        whole =
            second.sent &&
            ack != null &&
            ack['t'] == 'senkron-ek' &&
            ack['tamam'] == true;
        // What it could not take there.
        if (ack?['alinmayan'] case final List parts) {
          failed.addAll([for (final x in parts) '$x']);
        }
        if (!whole) {
          why(
            !second.sent
                ? 'ikinci adım gönderilemedi (${more.length} parça)'
                : ack == null
                ? 'ikinci adıma onay gelmedi (40 sn)'
                : 'ikinci adım onaylanmadı ${ack['t']} ${ack['tamam']}',
          );
        }
      } else if (!whole) {
        why('ilk adım sığmadı');
      }
    } catch (e) {
      why('hata: $e');
      rethrow;
    } finally {
      await ch.close();
    }
    _cameChanged(changed);
    if (!whole) return false;
    _keptAlike(peer.deviceId, failed);
    return true;
  }

  /// One own device's Senkron, its first message [m] come on [ch]: what
  /// it brought taken, what is here given, [ch] closed after. True when
  /// every part came and went.
  Future<bool> _answerOwnSync(OfficeChannel ch, Map<String, Object?> m) async {
    // Only to one of this person's own devices, by its key's proof.
    if (!ch.vouched) {
      await ch.close();
      return false;
    }
    final from = ch.peer.deviceId;
    final said = _heard(from, m);
    final old = actsOldForTesting;
    var changed = false;
    final failed = <String>{};
    var whole = false;
    _Next? next;
    try {
      final theirs = await _receivePacked(ch, m, 'parcalar');
      if (theirs == null) return false;
      changed = await _ownCame(_unpack(theirs), from, said, failed: failed);
      // What it said it can do is known now: all that may go, in
      // pieces when it said it can join them. The second step comes
      // when both said what they can do; it follows the answer, and is
      // listened for before the answer's last piece goes.
      final answer = await _sendPacked(
        ch,
        {'t': 'senkron', ..._said},
        'parcalar',
        _pack(await _ownParts(from, said, failed: failed)),
        canSplit: _splits(said),
      );
      whole = answer.sent;
      if (!old && said.protocol >= SyncCaps.protocol) {
        next = answer.then;
        final more = await answer.then.within(const Duration(seconds: 40));
        final packed = more != null && more['t'] == 'senkron-ek'
            ? await _receivePacked(ch, more, 'parcalar')
            : null;
        if (packed == null) {
          whole = false;
        } else {
          if (await _ownCame(_unpack(packed), from, said, failed: failed)) {
            changed = true;
          }
          await ch.send({
            't': 'senkron-ek',
            'tamam': true,
            if (failed.isNotEmpty) 'alinmayan': failed.toList(),
          });
          // Shut while the last word went: not said, not done.
          if (ch.closed) whole = false;
        }
      } else {
        answer.then.cancel();
      }
      if (whole) {
        _keptAlike(from, failed);
      }
    } catch (_) {
      // Not kept alike this time; the channel is shut all the same.
      whole = false;
    } finally {
      next?.cancel();
      _cameChanged(changed);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await ch.close();
    }
    return whole;
  }

  /// Senkron with one of the person's own devices reached over the relay
  /// ([link]): the same proof of who it is, the same exchange. False when
  /// it could not be done.
  Future<bool> syncOwnOver(OfficeWire link, String deviceId) async {
    final identity = _identity;
    if (identity == null || ownParts.isEmpty) {
      await link.close();
      return false;
    }
    final trusted = await _trusted(deviceId);
    if (trusted == null) {
      unawaited(
        RemoteLog.note('eşitleme ${RemoteLog.short(deviceId)}: tanınmıyor'),
      );
      await link.close();
      return false;
    }
    try {
      return await _syncOwnOver(
        await OfficeChannel.openOver(
          link: link,
          identity: identity,
          peer: trusted,
        ),
        deviceId,
      );
    } catch (e) {
      unawaited(
        RemoteLog.note('eşitleme ${RemoteLog.short(deviceId)}: kanal: $e'),
      );
      return false;
    }
  }

  /// A question only one of the person's own devices may ask (m['tur']),
  /// answered on [ch], closed after; [kinds], when given, the only ones
  /// answered (over the relay: not the bulky ones).
  Future<void> _answerOwnAsk(
    OfficeChannel ch,
    Map<String, Object?> m, {
    Set<String>? kinds,
  }) async {
    // A question only one of the person's own devices may ask.
    final answer = m['tur'] == 'buro-katil'
        ? _consent
        : ownAnswers['${m['tur']}'];
    if (!ch.vouched ||
        answer == null ||
        (kinds != null && !kinds.contains('${m['tur']}')) ||
        (kinds != null && relayHeavy.contains('${m['tur']}|${m['parca']}'))) {
      await ch.send({'t': 'kendi', 'yok': true});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await ch.close();
      return;
    }
    final (said, after) = await answer(m);
    final next = after == null
        ? null
        : ch.messages.first
              .timeout(const Duration(seconds: 40))
              .then<Map<String, Object?>?>((w) => w)
              .catchError((Object _) => null);
    await ch.send({...said, 't': 'kendi'});
    if (after != null) await after(await next);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await ch.close();
  }

  /// Files offered on [ch] ([m], 't' "offer"): taken unasked from one of
  /// the person's own devices, a member's message or task; asked of the
  /// lawyer otherwise.
  /// The transfer, once offered; null when there is none.
  Future<OfficeTransfer?> _takeOffer(
    OfficeChannel ch,
    Map<String, Object?> m,
  ) async {
    final meta = m['meta'] is Map ? m['meta'] as Map : const {};
    final forChat = meta['sohbet'] is String;
    // A folder's files from another own device (see FolderSync): only by
    // the person's key's proof, put aside until they are put in place.
    final forSync = meta['senkron'] is String;
    if (forSync && !ch.vouched) {
      await ch.close();
      return null;
    }
    final forTask = meta['gorev'] is String && meta['dosya'] is String;
    final folder = await inbox();
    final taskFolder = forTask
        // Each case to a folder of its own.
        ? p.join(
            folder.path,
            'Görevler',
            // Only letters and digits: the sender's words name no
            // folder outside the inbox.
            '${'${meta['gorev']}'.replaceAll(RegExp(r'[^A-Za-z0-9]'), '')}-'
                '${'${meta['dosya']}'.replaceAll(RegExp(r'[^A-Za-z0-9]'), '')}',
          )
        : null;
    final t = m['t'] == 'offer'
        ? OfficeTransfer.receive(
            channel: ch,
            offer: m,
            folder: forSync
                ? (await Directory(p.join(folder.path, '.folio-senkron'))
                      .create(recursive: true))
                : forChat
                ? (await Directory(p.join(folder.path, 'Mesajlar'))
                      .create(recursive: true))
                : taskFolder != null
                ? await Directory(taskFolder).create(recursive: true)
                : folder,
            onEnd: _ended,
          )
        : null;
    if (t == null) {
      await ch.close();
      return null;
    }
    transfers.removeWhere((old) => old.id == t.id && old.finished);
    _added(t);
    final chat = chats.of('${t.meta['sohbet'] ?? ''}');
    final writer = ch.peer.deviceId;
    if (chat != null &&
        _mayHear(chat, writer) &&
        (chat.kind != ChatKind.broadcast || ledger.isManager(writer))) {
      // A member's file with a message: taken unasked.
      await t.accept();
      return t;
    }
    final task = tasks.of('${t.meta['gorev'] ?? ''}');
    if (task != null &&
        task.by == ledger.personOf(ch.peer.deviceId) &&
        ledger.member(ch.peer.deviceId) != null) {
      // A case of a task given to this device, from its giver.
      await t.accept();
      return t;
    }
    if (ch.vouched || forSync) {
      // From one of this person's own devices, by its key's proof:
      // theirs already.
      await t.accept();
      return t;
    }
    if (_accepted.contains(t.id)) {
      await t.accept();
    } else {
      incomingOffer.value = t;
    }
    return t;
  }

  /// Whether files offered over the relay ([m]) are a few documents sent
  /// by the lawyer: [relayMostBytes] at most, none of a folder's or of
  /// UYAP's in bulk (those wait for one network).
  @visibleForTesting
  static bool lightOffer(Map<String, Object?> m) {
    final meta = m['meta'];
    if (meta is Map && meta['senkron'] != null) return false;
    var size = 0;
    for (final f in m['files'] as List? ?? const []) {
      final n = f is Map ? f['s'] : null;
      // Whole numbers only, compared before they are added: two of the
      // largest would wrap round to a small sum.
      if (n is! int || n < 0 || n > relayMostBytes - size) return false;
      size += n;
    }
    return true;
  }

  /// The other end of [syncOwnOver]: [deviceId], one of the person's own
  /// devices, come to this one's room on the relay. Only it is let in, by
  /// its key and the person's; only Senkron is answered, nothing else the
  /// network answers (an office's ledger, a task, a message). True when
  /// every part came and went.
  Future<bool> answerOwnOver(OfficeWire link, String deviceId) async {
    final identity = _identity;
    if (identity == null || ownParts.isEmpty) {
      await link.close();
      return false;
    }
    try {
      final hello = await link.messages.first.timeout(
        const Duration(seconds: 20),
      );
      if (hello['t'] != 'hello' || hello['id'] != deviceId) {
        await link.close();
        return false;
      }
      final ch = await OfficeChannel.accept(
        link: link,
        hello: hello,
        identity: identity,
        known: (id) async {
          if (id != deviceId) return null;
          final trusted = await _trusted(id);
          return trusted != null && trusted.userId == identity.userId
              ? trusted
              : null;
        },
      );
      if (ch == null) return false;
      if (!ch.vouched || ch.peer.deviceId != deviceId) {
        await ch.close();
        return false;
      }
      unawaited(_metOwn(ch));
      final m = await ch.messages.first.timeout(const Duration(seconds: 20));
      // Questions come many at a first keeping alike: not each written.
      if (m['t'] != 'kendi') {
        unawaited(
          RemoteLog.note(
            'yanıt ${RemoteLog.short(deviceId)}: ${m['t']}'
            '${m['tur'] == null ? '' : ' ${m['tur']}'}'
            '${m['t'] == 'offer' && !lightOffer(m) ? ' (fazla büyük, alınmadı)' : ''}',
          ),
        );
      }
      switch (m['t']) {
        case 'senkron':
          return await _answerOwnSync(ch, m);
        case 'kendi':
          // The light questions only (relayKinds).
          await _answerOwnAsk(ch, m, kinds: relayKinds);
          return false;
        case 'akis' when m['tur'] == 'canli':
          // A live document from another own device: the room is held
          // while it is shown, the relay's talk the document's till then.
          final handler = streams['canli'];
          if (handler == null) {
            await ch.close();
            return false;
          }
          await handler(ch, m, own: true, member: false, guest: false);
          await ch.done.timeout(const Duration(hours: 12), onTimeout: () {});
          return false;
        case 'offer' when lightOffer(m):
          // The room held until the files came whole, failed or were
          // turned down: the relay's talk is theirs till then.
          final t = await _takeOffer(ch, m);
          if (t != null && !t.finished) {
            final done = Completer<void>();
            void watch() {
              if (t.finished && !done.isCompleted) done.complete();
            }

            t.addListener(watch);
            try {
              await done.future.timeout(const Duration(minutes: 10));
            } on TimeoutException {
              await ch.close();
            } finally {
              t.removeListener(watch);
            }
          }
          return false;
        default:
          await ch.close();
          return false;
      }
    } catch (e) {
      unawaited(RemoteLog.note('yanıt ${RemoteLog.short(deviceId)}: hata $e'));
      await link.close();
      return false;
    }
  }

  /// Starts knowing [peer] by a code; null while another is being known.
  OfficePairing? pair(OfficePeer peer) {
    final identity = _identity, self = _self;
    if (identity == null || self == null) return null;
    if (_pairingBusy) return null;
    final pairing = _pairing = OfficePairing.start(
      identity: identity,
      self: self,
      peer: peer,
      onKnown: _pairedNow,
    );
    _watchPairing(pairing);
    return pairing;
  }

  /// Forgets a known device: it must be known by its code again before
  /// anything goes to it or comes from it.
  Future<void> forget(String deviceId) async {
    await _known.forget(deviceId);
    await _loadKnown();
    await forgotten?.call(deviceId);
    notifyListeners();
  }

  /// Told of a known device forgotten here: the colleagues' proposals
  /// decided here from then on when it was the one deciding (R6).
  Future<void> Function(String deviceId)? forgotten;

  /// A known device's encrypted talk: an offer of files, for now.
  Future<void> _talk(
    OfficeWire link,
    Map<String, Object?> hello,
    OfficeIdentity identity,
  ) async {
    // The grant a guest is let in under, taken as it is let in.
    KnownDevice? grant;
    final ch = await OfficeChannel.accept(
      link: link,
      hello: hello,
      identity: identity,
      known: (id) async {
        final trusted = await _trusted(id);
        if (trusted != null) return trusted;
        return grant = _guests[id];
      },
    );
    if (ch == null) return;
    final id = ch.peer.deviceId;
    // Forgotten here: not let back in by the person's key alone.
    if (_forgotten.contains(id) && _knownDevices[id] == null) {
      await ch.close();
      return;
    }
    // Let in as a guest, or not, fixed now: by the grant it came under,
    // not by what it later says of itself.
    final viaGuest = grant != null && !ch.vouched;
    if (viaGuest) {
      // Its grant gone while it was let in, or too many channels open:
      // shut, never taken another way.
      if (!identical(_guests[id], grant) ||
          (_guestChannels[id]?.length ?? 0) >= _guestChannelLimit) {
        await ch.close();
        return;
      }
      _guestChannel(id, ch);
    } else {
      unawaited(_metOwn(ch));
    }
    late final StreamSubscription<Map<String, Object?>> first;
    // A guest's first word is waited for a while, not for ever.
    final waited = viaGuest
        ? Timer(const Duration(seconds: 20), () => unawaited(ch.close()))
        : null;
    first = ch.messages.listen((m) async {
      waited?.cancel();
      await first.cancel();
      // A guest may ask for the live document's channel and nothing else,
      // and only while its grant stands.
      if (viaGuest && (m['t'] != 'akis' || !identical(_guests[id], grant))) {
        await ch.close();
        return;
      }
      if (m['t'] == 'kullanici') {
        // Said back once kept: the giver counts it as the person's then.
        if (await _adopt(ch, m['tohum'])) {
          await ch.send({'t': 'kullanici-tamam'});
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        await ch.close();
        return;
      }
      if (m['t'] == 'sohbet') {
        final theirs = Chat.fromJson(m['sohbet']);
        final from = ch.peer.deviceId;
        if (theirs != null &&
            ledger.member(from) != null &&
            await chats.merge(
              theirs,
              from: ledger.personOf(from),
              mayBroadcast: ledger.isManager,
              added: (msg) => _messageCame(theirs.id, msg),
              authentic: _messageAuthentic,
              me: me,
            )) {
          notifyListeners();
        }
        final mine = theirs == null ? null : chats.of(theirs.id);
        // A talk's words only to who is in it: its id is no secret.
        final hears = mine != null && _mayHear(mine, from);
        final has = m['var'] is List
            ? {for (final id in m['var'] as List) '$id'}
            : null;
        final here = {for (final x in mine?.messages ?? const []) x.id};
        // What it lacks; to an older Folio, that says not what it has, the
        // whole, or of a long talk its newest.
        final lacks = !hears
            ? const <ChatMessage>[]
            : [
                for (final x in mine.messages)
                  if (has == null || !has.contains(x.id)) x,
              ];
        final page = chatPage(lacks);
        await ch.send({
          't': 'sohbet',
          'sohbet': hears ? mine.toJson(part: page) : null,
          if (has != null && hears) ...{
            'eksik': [
              for (final id in has)
                if (!here.contains(id)) id,
            ],
            if (page.length < lacks.length) 'dahasi': true,
          },
        });
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await ch.close();
        // The one that asked is there: its files go to it now, though this
        // device may not have heard it on the network itself.
        final asker = _peers[from];
        if (mine != null && _mayHear(mine, from) && asker?.host != null) {
          unawaited(_sendPending(asker!, mine).catchError((Object _) {}));
        }
        return;
      }
      if (m['t'] == 'gorev') {
        final theirs = OfficeTask.fromJson(m['gorev']);
        final from = ch.peer.deviceId;
        if (theirs != null &&
            ledger.member(from) != null &&
            await tasks.merge(
              theirs,
              from: ledger.personOf(from),
              added: (e) => _taskMoved(theirs.id, e),
              authentic: _taskAuthentic,
              mayCreate: _mayCreate,
              own: ch.vouched && ledger.personOf(from) == me,
            )) {
          notifyListeners();
        }
        final mine = theirs == null ? null : tasks.of(theirs.id);
        await ch.send({
          't': 'gorev',
          'gorev': mine != null && _maySee(mine, from) ? mine.toJson() : null,
        });
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await ch.close();
        return;
      }
      if (m['t'] == 'buro-sor') {
        final from = ch.peer.deviceId;
        final answer = officeAnswers['${m['tur']}'];
        final said = answer == null || ledger.member(from) == null
            ? null
            : await answer(m, from);
        await ch.send({
          ...?said,
          't': 'buro-sor',
          if (said == null) 'yok': true,
        });
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await ch.close();
        return;
      }
      if (m['t'] == 'buro-parca') {
        // An office part another member sends: taken where it is on here,
        // and this one's sent back, made for them, in pieces when the
        // other said it can join them; what needs something of the other,
        // or was too large for its first message, in a second step (R0,
        // R10).
        final from = ch.peer.deviceId;
        final said = _heard(from, m);
        final name = '${m['ad']}';
        final part = officeParts[name];
        final old = actsOldForTesting;
        _Next? next;
        try {
          final may =
              part != null &&
              ledger.member(from) != null &&
              (old || _partWith(from, name, said));
          Object? mine;
          if (may) {
            if (m['veri'] != null && await part.merge(m['veri'], from)) {
              notifyListeners();
            }
            mine = await part.export(from);
          }
          final head = {'t': 'buro-parca', ..._said, 'ad': name};
          final _Next then;
          if (!old &&
              said.protocol >= SyncCaps.protocol &&
              jsonEncode(mine).length > pieceSize) {
            // Too large for one message: in pieces, or put off for one
            // that cannot take them (R10), never cut by the line's limit.
            then = (await _sendPacked(
              ch,
              head,
              'veriPaket',
              _pack({'veri': mine}),
              canSplit: _splits(said),
            )).then;
          } else {
            then = _next(ch);
            await ch.send({...head, 'veri': mine});
          }
          next = then;
          if (!old && said.protocol >= SyncCaps.protocol) {
            final more = await then.within(const Duration(seconds: 40));
            if (more != null &&
                more['t'] == 'buro-parca-ek' &&
                more['ad'] == name) {
              final theirs = await _officeLoad(ch, more);
              if (may && theirs != null && await part.merge(theirs, from)) {
                notifyListeners();
              }
              // Whole, or not said to be.
              await ch.send({
                't': 'buro-parca-ek',
                'ad': name,
                'tamam': theirs != null || !may,
              });
            }
          }
        } catch (_) {
          // A part that would not merge: told by the other's waiting in
          // vain; the channel is shut all the same.
        } finally {
          next?.cancel();
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await ch.close();
        }
        return;
      }
      if (m['t'] == 'kendi') {
        await _answerOwnAsk(ch, m);
        return;
      }
      if (m['t'] == 'akis') {
        final handler = streams['${m['tur']}'];
        final own = ch.vouched;
        final member = !viaGuest && ledger.member(id) != null;
        final guest = viaGuest;
        // A document shown live may come from a device known by a code too,
        // neither the person's nor the office's: it is asked before it is
        // shown (lib/services/live/live_share.dart). A phone paired so
        // closed the channel at once, and the sharer read "ayrıldı" (23
        // Ekim 2026).
        final known =
            !viaGuest && m['tur'] == 'canli' && _knownDevices.containsKey(id);
        if (handler == null || (!own && !member && !guest && !known)) {
          await ch.close();
          return;
        }
        await handler(ch, m, own: own, member: member, guest: guest);
        return;
      }
      if (m['t'] == 'senkron') {
        await _answerOwnSync(ch, m);
        return;
      }
      if (m['t'] == 'defter') {
        await _ledgerCame(m['kayit']);
        // An office's records only from one of it: one met here, not of
        // the office whose ledger it holds, passes on no one's names.
        await ch.send({
          't': 'defter',
          'kayit': ledger.isOf(me) ? ledger.records : const [],
        });
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await ch.close();
        return;
      }
      await _takeOffer(ch, m);
    });
  }

  /// A device this one talks to: one it knows, or a member of its office.
  /// Never a guest: a guest is let in by its grant alone, on a channel it
  /// opens ([_talk]), and asked for by [openStream] with `guest`.
  Future<KnownDevice?> _trusted(String deviceId) async =>
      await _known.of(deviceId) ?? ledger.member(deviceId)?.asKnown;

  /// Who is a guest only (lib/services/live/live_share.dart): known for
  /// one live document, in memory, by a code both screens showed; not
  /// the person's, not the office's, not a device known. What a device
  /// says of itself on the network does not change it.
  /// The device [grant] was paired by, when this one knows it already by
  /// the very same key: one of the person's own, or a member of the office,
  /// who joined a live document by its code. Not a guest then; one only
  /// saying it is such a device has not its key, and stays a guest.
  KnownDevice? knownByGrant(KnownDevice grant) {
    final known = _knownDevices[grant.deviceId];
    return known != null &&
            known.publicKey.isNotEmpty &&
            known.publicKey == grant.publicKey
        ? known
        : null;
  }

  bool isGuestOnly(String deviceId) =>
      _guests.containsKey(deviceId) &&
      !_knownDevices.containsKey(deviceId) &&
      ledger.member(deviceId) == null;

  /// Guests, by the grant each pairing made: a grant is the very object,
  /// so that one let go is not mistaken for one made since. Their person
  /// is no one's ([_guestGrant]): never taken for this person's own.
  final _guests = <String, KnownDevice>{};

  /// The channels a guest has, closed when it is forgotten.
  final _guestChannels = <String, Set<OfficeChannel>>{};

  /// How many channels a guest may have open at once.
  static const _guestChannelLimit = 4;

  /// The grant [deviceId] has as a guest now, if any.
  KnownDevice? guestGrant(String deviceId) => _guests[deviceId];

  static KnownDevice _guestGrant(KnownDevice d) => KnownDevice(
    deviceId: d.deviceId,
    userId: '',
    publicKey: d.publicKey,
    name: d.name,
    device: d.device,
    platform: d.platform,
    knownAt: d.knownAt,
    code: d.code,
  );

  void _guestChannel(String deviceId, OfficeChannel ch) {
    _guestChannels.putIfAbsent(deviceId, () => {}).add(ch);
    unawaited(
      ch.done.whenComplete(() {
        final set = _guestChannels[deviceId];
        set?.remove(ch);
        if (set != null && set.isEmpty) _guestChannels.remove(deviceId);
      }),
    );
  }

  /// The guests' hosts this Folio joined: only from them is a document
  /// taken, not from a guest that joined this one.
  final _joinedAsGuest = <String>{};
  bool joinedAsGuest(String deviceId) => _joinedAsGuest.contains(deviceId);

  /// The name [deviceId] gave: its announcement's, else a guest's own.
  String? peerNamed(String deviceId) {
    final n = _peers[deviceId]?.name ?? _guests[deviceId]?.name;
    return n == null || n.isEmpty ? null : n;
  }

  /// Taking guests: announced so, by the lawyer's name.
  bool get guestsOpen => _guestsOpen;
  bool _guestsOpen = false;

  /// On the network for a live document alone, not by the user's choice:
  /// gone from it, nothing remembered, when that ends.
  bool _quiet = false;

  /// Asked to remember being on the network while a join was under way.
  bool _rememberWhenJoined = false;

  /// The pairing a guest this Folio invited is making with it now.
  OfficePairing? _guestAsking;

  /// The one sharing to guests now: one document at a time, the last to
  /// ask; a guest that joins is told to it alone.
  Object? get guestOwner => _guestOwner;
  Object? _guestOwner;
  String _guestTitle = '';
  void Function(KnownDevice grant, String name, String office)? _onGuest;
  void Function(String deviceId, OfficePairing pairing)? _onGuestPairing;

  /// The guests invited, each by the document that invited it: only they
  /// may pair as guests, and each only for that document.
  final _invitedGuests = <String, Object>{};

  void _turnAwayAsking() {
    final asking = _guestAsking;
    _guestAsking = null;
    asking?.reject();
  }

  /// Takes guests for [owner], the document titled [title]: this Folio on
  /// the network, by name, saying it shares a document; joined for it
  /// alone if it was not. A guest it invited ([inviteGuest]) that joins
  /// is told to [onGuest], by its grant; its pairing, while it is made,
  /// to [onPairing]. Another document taking guests before is taken them
  /// from, its guest pairing now turned away.
  Future<void> openToGuests(
    Object owner, {
    required String title,
    required void Function(KnownDevice grant, String name, String office)
    onGuest,
    void Function(String deviceId, OfficePairing pairing)? onPairing,
  }) async {
    if (!identical(_guestOwner, owner)) {
      _turnAwayAsking();
      _invitedGuests.clear();
    }
    _guestOwner = owner;
    _guestTitle = title;
    _onGuest = onGuest;
    _onGuestPairing = onPairing;
    _guestsOpen = true;
    if (!_joined && !_starting) {
      _quiet = true;
      await join(remember: false);
    } else {
      await _serial(_announceAgain);
    }
    notifyListeners();
  }

  /// Takes guests no more, if [owner] is the one taking them.
  Future<void> closeToGuests(Object owner) async {
    if (!identical(_guestOwner, owner)) return;
    _guestOwner = null;
    _onGuest = null;
    _onGuestPairing = null;
    _guestsOpen = false;
    _invitedGuests.clear();
    _turnAwayAsking();
    await _serial(_announceAgain);
    await _maybeQuiet();
    notifyListeners();
  }

  /// The Folios on the network that may be invited as guests: not the
  /// person's own, nor the office's, nor a device known, which are shown
  /// a document the way they are known.
  List<OfficePeer> get invitableGuests => [
    for (final p in _peers.values)
      if (p.invitable &&
          p.online &&
          p.host != null &&
          p.port != 0 &&
          p.deviceId != _self?.deviceId &&
          p.userId != _identity?.userId &&
          ledger.member(p.deviceId) == null &&
          !_knownDevices.containsKey(p.deviceId))
        p,
  ];

  /// Invites [guest] to [owner]'s document, the one taking guests: its
  /// Folio asks its user, and if they join, pairs with this one, both
  /// screens showing the code. False when it could not be told.
  Future<bool> inviteGuest(Object owner, OfficePeer guest) async {
    final self = _self, host = guest.host;
    if (self == null ||
        !identical(_guestOwner, owner) ||
        host == null ||
        guest.port == 0) {
      return false;
    }
    _invitedGuests[guest.deviceId] = owner;
    try {
      final link = await OfficeLink.connect(
        host,
        guest.port,
        timeout: const Duration(seconds: 5),
      );
      try {
        final answer = link.messages.first.timeout(const Duration(seconds: 5));
        link.send({
          't': 'canlidavet',
          'id': self.deviceId,
          'n': self.name,
          'c': self.device,
          'pt': self.port,
          'baslik': _guestTitle,
        });
        return (await answer)['t'] == 'tamam';
      } finally {
        await link.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// [deviceId] invited by [owner] no more: its pairing, if under way,
  /// turned away.
  void uninviteGuest(Object owner, String deviceId) {
    if (!identical(_invitedGuests[deviceId], owner)) return;
    _invitedGuests.remove(deviceId);
    if (_guestAsking?.other?.deviceId == deviceId) _turnAwayAsking();
  }

  /// A Folio inviting this one to the document it shares live, to be
  /// answered here: joined, it is paired with by a code first.
  final liveInvite = ValueNotifier<GuestInvite?>(null);

  /// When each Folio last invited this one: one inviting again and again
  /// is not heard each time.
  final _invitedAt = <String, DateTime>{};

  /// An invitation heard: taken while this Folio may be invited and is
  /// answering no other, then the line put down.
  void _invited(OfficeLink link, Map<String, Object?> m) {
    String said(String k, [int most = 120]) {
      final v = '${m[k] ?? ''}'.trim();
      return v.length > most ? v.substring(0, most) : v;
    }

    final id = said('id', 80);
    final known = _peers[id];
    final host = known?.host ?? link.remoteHost;
    final port = (known?.port ?? 0) != 0
        ? known!.port
        : (m['pt'] is int ? m['pt'] as int : 0);
    final now = DateTime.now();
    final last = _invitedAt[id];
    final busy = liveInvite.value != null || (_pairingBusy);
    if (!_invitable ||
        id.isEmpty ||
        id == _self?.deviceId ||
        busy ||
        host == null ||
        port <= 0 ||
        port > 65535 ||
        (last != null && now.difference(last) < const Duration(seconds: 5))) {
      link.send({'t': 'hayir'});
      unawaited(link.close());
      return;
    }
    _invitedAt[id] = now;
    final name = said('n', 80);
    liveInvite.value = GuestInvite(
      from: OfficePeer(
        deviceId: id,
        userId: known?.userId ?? '',
        name: name,
        device: said('c', 80),
        platform: known?.platform ?? OfficePlatform.other,
        host: host,
        port: port,
      ),
      name: name,
      title: said('baslik', 200),
    );
    link.send({'t': 'tamam'});
    unawaited(link.close());
  }

  /// Looked around for whom a document may be shared with: on the
  /// network for it alone if not already.
  Future<void> lookForLive(bool look) async {
    _lookingForLive = look;
    if (look && !_joined && !_starting) {
      _quiet = true;
      await join(remember: false);
    }
    await _maybeQuiet();
  }

  bool _lookingForLive = false;

  /// Asks [host] to be shown its document, as a guest named [name] of
  /// [office]: both screens show a code, both users confirm it.
  OfficePairing? joinAsGuest(
    OfficePeer host, {
    required String name,
    String office = '',
  }) {
    final identity = _identity, self = _self;
    if (identity == null || self == null) return null;
    if (_pairingBusy) return null;
    final pairing = _pairing = OfficePairing.start(
      identity: identity,
      self: self,
      peer: host,
      onKnown: (d) async {
        _guests[d.deviceId] = _guestGrant(d);
        _joinedAsGuest.add(d.deviceId);
      },
      guest: (name: name, office: office),
    );
    _letGo(pairing);
    return pairing;
  }

  /// A guest's pairing let go once it ended: what it holds (the sharing
  /// it was for, and through it the document) is not kept by it.
  void _letGo(OfficePairing pairing) {
    void ended() {
      if (!pairing.finished) return;
      pairing.removeListener(ended);
      if (identical(_pairing, pairing)) _pairing = null;
    }

    pairing.addListener(ended);
    ended();
  }

  /// [deviceId] a guest no more: forgotten, its channels closed, and this
  /// Folio off the network again if it was on it for guests alone. With
  /// [grant], only that grant: not one a later pairing made.
  Future<void> forgetGuest(String deviceId, [KnownDevice? grant]) async {
    final now = _guests[deviceId];
    if (grant != null && !identical(now, grant)) return;
    _guests.remove(deviceId);
    _joinedAsGuest.remove(deviceId);
    final channels = _guestChannels.remove(deviceId)?.toList() ?? const [];
    for (final ch in channels) {
      unawaited(ch.close().catchError((Object _) {}));
    }
    await _maybeQuiet();
  }

  /// Joining, leaving and announcing again, one after another: none
  /// finding the network half made by another.
  Future<void> _serial(Future<void> Function() step) {
    final next = _steps.then((_) => step());
    _steps = next.catchError((Object _) {});
    return next;
  }

  Future<void> _steps = Future<void>.value();

  Future<void> _maybeQuiet() => _serial(() async {
    if (!_quiet ||
        !_joined ||
        _invitable ||
        _guestsOpen ||
        _lookingForLive ||
        _guests.isNotEmpty) {
      return;
    }
    _quiet = false;
    await _close();
    _joined = false;
    _peers.clear();
    notifyListeners();
  });

  Future<void> _announceAgain() async {
    final identity = _identity, server = _server;
    if (!_joined || identity == null || server == null) return;
    // Where it is reached stays what it was.
    final next = (await _describe(identity, server.port)).keepingPlaceOf(_self);
    if (_broadcast == null) {
      _self = next;
      return;
    }
    await _broadcast?.stop();
    _self = next;
    await _announce(next);
  }

  bool isTrusted(String deviceId) =>
      _knownDevices.containsKey(deviceId) ||
      ledger.member(deviceId) != null ||
      _ownOnNetwork(deviceId);

  /// A device on the network under this person's key: believed only when
  /// its certificate holds, in the channel's handshake.
  bool _ownOnNetwork(String deviceId) {
    final me = _identity?.userId;
    return me != null && _peers[deviceId]?.userId == me;
  }

  /// What a channel to [peer] is opened against: the device as known, or
  /// one of the person's own with its key to be shown and vouched for.
  Future<KnownDevice?> _trustedFor(OfficePeer peer) async {
    // Forgotten here: no channel to it by the person's key alone.
    if (_forgotten.contains(peer.deviceId)) return null;
    final known = await _trusted(peer.deviceId);
    if (known != null || !_ownOnNetwork(peer.deviceId)) return known;
    return KnownDevice(
      deviceId: peer.deviceId,
      userId: peer.userId,
      publicKey: '',
      name: peer.name,
      device: peer.device,
      platform: peer.platform,
      knownAt: DateTime.now(),
    );
  }

  /// Devices that, knowing this one, both said are the same person's:
  /// from them alone is a person's key taken.
  final _ownConsent = <String>{};

  int get _ownCount =>
      _knownDevices.values.where((d) => d.userId == _identity?.userId).length;

  void _watchPairing(OfficePairing pairing) {
    pairing.ownCount = _ownCount;
    pairing.member = ledger.member(_self?.deviceId ?? '') != null;
    void done() {
      if (pairing.state != PairingState.done || !pairing.bothMine) return;
      pairing.removeListener(done);
      final other = pairing.other;
      if (other == null) return;
      _ownConsent.add(other.deviceId);
      // Where it was reached: met there again though never announced.
      final host = other.host;
      if (host != null && other.port > 0) {
        unawaited(_rememberPlace(other.deviceId, host, other.port));
      }
      // Over the relay the key goes over the pairing's own line.
      if (pairing.keepLink) return;
      unawaited(
        _unify(
          pairing,
          other,
          mine: pairing.ownCount,
          theirs: pairing.theirOwnCount,
          memberHere: pairing.member,
          memberThere: pairing.theirMember,
        ),
      );
    }

    pairing.addListener(done);
  }

  /// Two devices of one person, each with a key of its own: the smaller
  /// key's id is kept, and given to the other over a sealed channel.
  Future<void> _unify(
    OfficePairing pairing,
    OfficePeer other, {
    required int mine,
    required int theirs,
    bool memberHere = false,
    bool memberThere = false,
  }) async {
    final identity = _identity;
    if (identity == null) return;
    if (other.userId == identity.userId) {
      pairing.markKeyed(true);
      return;
    }
    // An office member's key is kept, the office knowing them by it; else
    // the key shared by more devices; else the smaller id's. Both devices
    // say what they know of it, so both decide alike.
    final keep = memberHere != memberThere
        ? memberHere
        : mine != theirs
        ? mine > theirs
        : identity.userId.compareTo(other.userId) < 0;
    if (!keep) {
      // Given by the other: told once it came, or did not.
      for (var i = 0; i < 150; i++) {
        if (_identity?.userId == other.userId) {
          pairing.markKeyed(true);
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      pairing.markKeyed(false);
      return;
    }
    // The other may still be writing down whom it came to know, and turns
    // the key away till then: given again, not once.
    var ok = false;
    final until = DateTime.now().add(const Duration(seconds: 20));
    for (var i = 1; !ok; i++) {
      ok = await _giveKey(identity, other);
      if (ok ||
          !identical(_identity, identity) ||
          DateTime.now().isAfter(until)) {
        break;
      }
      await Future<void>.delayed(
        Duration(milliseconds: i < 5 ? 300 * i : 1500),
      );
    }
    pairing.markKeyed(ok);
  }

  /// This person's key given to [other], their own device just known: true
  /// once it says it kept it.
  Future<bool> _giveKey(OfficeIdentity identity, OfficePeer other) async {
    try {
      final seen = _peers[other.deviceId] ?? other;
      final host = seen.host;
      final trusted = await _trusted(other.deviceId);
      if (host == null || seen.port == 0 || trusted == null) return false;
      final ch = await OfficeChannel.open(
        identity: identity,
        peer: trusted,
        host: host,
        port: seen.port,
      );
      try {
        final said = _next(ch);
        await ch.send({
          't': 'kullanici',
          'tohum': base64Encode(await identity.userSeed()),
        });
        final back = await said.within(const Duration(seconds: 10));
        if (back?['t'] != 'kullanici-tamam') return false;
        // Counted as this person's only once it took the key.
        await _knownNow(
          KnownDevice(
            deviceId: trusted.deviceId,
            userId: identity.userId,
            publicKey: trusted.publicKey,
            name: trusted.name,
            device: trusted.device,
            platform: trusted.platform,
            knownAt: trusted.knownAt,
            code: trusted.code,
          ),
        );
        return true;
      } finally {
        await ch.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// A person's key from their own device that both said is theirs.
  Future<bool> _adopt(OfficeChannel ch, Object? seed) async {
    final identity = _identity, self = _self;
    if (identity == null || self == null || seed is! String) return false;
    final bytes = base64Decode(seed);
    if (bytes.length != 32) return false;
    // Taken already, and the word that it was did not reach the giver.
    if (listEquals(bytes, await identity.userSeed())) return true;
    if (!_ownConsent.remove(ch.peer.deviceId)) return false;
    final next = await identity.adoptUser(bytes);
    // Not kept where this device's keys are kept: not taken, the other
    // told nothing was. With no keyring at all, keys are this run's alike.
    if (!next.kept && identity.kept) return false;
    _identity = next;
    _self = OfficePeer(
      deviceId: self.deviceId,
      userId: next.userId,
      name: self.name,
      device: self.device,
      platform: self.platform,
      host: self.host,
      port: self.port,
    );
    // The known record of the giver is under the person's key now too.
    final giver = _knownDevices[ch.peer.deviceId];
    if (giver != null) {
      await _knownNow(
        KnownDevice(
          deviceId: giver.deviceId,
          userId: next.userId,
          publicKey: giver.publicKey,
          name: giver.name,
          device: giver.device,
          platform: giver.platform,
          knownAt: giver.knownAt,
          code: giver.code,
        ),
      );
    }
    if (_broadcast != null) {
      await _broadcast?.stop();
      await _announce(_self!);
    }
    notifyListeners();
    return true;
  }

  /// One of the person's own devices, met over a vouched channel: known
  /// from now on, with no code asked.
  Future<void> _metOwn(OfficeChannel ch) async {
    await _metOwnDevice(ch.peer);
    if (ch.vouched) await _takeInOwn(ch.peer);
  }

  /// One of this person's own devices, by its key's proof, not yet of the
  /// office this device is in: added as theirs, so that their tasks and
  /// talks are on it too (docs/buro.md, Senkron).
  Future<void> _takeInOwn(KnownDevice d) async {
    final identity = _identity;
    if (identity == null || d.publicKey.isEmpty || !ledger.exists) return;
    if (ledger.member(identity.deviceId) == null) return;
    if (ledger.member(d.deviceId) != null) return;
    final office = ledger.officeId!;
    final answer = await askOwn(
      d.deviceId,
      'buro-katil',
      body: {'buro': office, 'kisi': me},
    );
    final consent = answer?['onay'], certificate = answer?['uc'];
    if (consent is! String || certificate is! String) return;
    if (await ledger.addOwnDevice(
          identity,
          d,
          consent: consent,
          certificate: certificate,
        ) ==
        null) {
      notifyListeners();
      unawaited(_shareLedger());
      await _queueForNewDevices();
    }
  }

  Future<void> _metOwnDevice(KnownDevice p) async {
    if (p.userId != _identity?.userId || p.publicKey.isEmpty) return;
    if (_knownDevices.containsKey(p.deviceId)) return;
    if (_forgotten.contains(p.deviceId)) return;
    await _knownNow(p);
  }

  Future<void> _ledgerCame(Object? records) async {
    if (records is List && await ledger.merge(records, me: me)) {
      notifyListeners();
      unawaited(_shareLedger());
      await _queueForNewDevices();
    }
  }

  /// A device added to a person a task here was given to gets its cases
  /// too: queued as for the others, not again where they came.
  Future<void> _queueForNewDevices() async {
    var queued = false;
    for (final MapEntry(key: key, value: paths) in packages.sources.entries) {
      final scope = taskScopeOf(key);
      if (scope == null) continue;
      final task = tasks.of(scope.$1);
      if (task == null || task.by != me || !task.open) continue;
      for (final id in _devicesOf(task.assignees.keys)) {
        final each = '$key|$id';
        if (packages.pending.containsKey(each) ||
            packages.delivered.contains(each)) {
          continue;
        }
        packages.pending[each] = paths;
        queued = true;
      }
    }
    if (queued) await packages.save();
  }

  /// The ledger said to a trusted device on the network, and theirs heard.
  Future<void> _syncLedger(OfficePeer peer) async {
    final identity = _identity;
    final host = peer.host;
    if (identity == null || host == null || peer.port == 0) return;
    final trusted = await _trustedFor(peer);
    if (trusted == null || (!ledger.exists && !isTrusted(peer.deviceId))) {
      return;
    }
    try {
      final ch = await OfficeChannel.open(
        identity: identity,
        peer: trusted,
        host: host,
        port: peer.port,
      );
      unawaited(_metOwn(ch));
      // Shut whatever comes of it, an answer not coming among them: else
      // a phone gone to sleep mid-way leaves one open each time it is met.
      final Map<String, Object?> m;
      try {
        final reply = ch.messages.first.timeout(const Duration(seconds: 10))
          ..ignore();
        await ch.send({
          't': 'defter',
          'kayit': ledger.isOf(me) ? ledger.records : const [],
        });
        m = await reply;
      } finally {
        await ch.close();
      }
      if (m['t'] == 'defter' && m['kayit'] is List) {
        if (await ledger.merge(m['kayit'] as List, me: me)) {
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  /// After a change: to every trusted device on the network.
  Future<void> _shareLedger() async {
    for (final peer in _peers.values.toList()) {
      if (peer.online && isTrusted(peer.deviceId)) {
        await _syncLedger(peer);
      }
    }
  }

  final _ledgerSynced = <String>{};

  /// Whether this device may give a task to [to]: a manager to anyone, a
  /// lawyer to themself, a trainee or a secretary; no one else.
  bool mayGive(String to) => _mayGiveFrom(me, to);

  /// This device's person in the office (see [OfficeMember.person]): whom
  /// its tasks are given to and its talks are had with.
  String get me => ledger.personOf(_self?.deviceId ?? '');

  /// Every device of [people] in the office, but this one.
  Set<String> _devicesOf(Iterable<String> people) =>
      {for (final p in people) ...ledger.devicesOf(p)}..remove(_self?.deviceId);

  /// The same rule for any member: what a task that came is checked by.
  bool _mayGiveFrom(String giver, String to) {
    final me = ledger.member(giver);
    final them = ledger.member(to);
    if (me == null || them == null) return false;
    return switch (me.role) {
      OfficeRole.manager => true,
      OfficeRole.lawyer =>
        them.person == me.person ||
            them.role == OfficeRole.trainee ||
            them.role == OfficeRole.secretary,
      _ => false,
    };
  }

  /// Gives a task; why not, in the user's words, when it cannot be.
  Future<String?> giveTask({
    required String title,
    required List<String> to,
    String note = '',
    DateTime? due,
    TaskPriority priority = TaskPriority.normal,
    List<TaskCase> cases = const [],
    Map<String, TaskPackage> packed = const {},
    TaskHearing? hearing,
  }) async {
    final self = _self;
    if (self == null) return 'Önce büro ağına katılın.';
    if (title.trim().isEmpty) return 'Görevin ne olduğunu yazın.';
    if (to.isEmpty) return 'Görevin kime verileceğini seçin.';
    for (final id in to) {
      if (!mayGive(id)) {
        final who = ledger.member(id)?.name ?? 'bu kişi';
        return '$who için görev verme yetkiniz yok.';
      }
    }
    // A trainee's work is under a lawyer: the giver, unless a trainee.
    final trainee = to.any(
      (id) => ledger.member(id)?.role == OfficeRole.trainee,
    );
    final task = OfficeTask(
      id: OfficeTask.newId(),
      title: title.trim(),
      by: me,
      byName: self.name,
      assignees: {for (final id in to) id: ledger.member(id)?.name ?? ''},
      createdAt: DateTime.now(),
      note: note.trim(),
      due: due,
      priority: priority,
      cases: cases,
      supervisor: trainee ? self.name : '',
      hearing: hearing,
    );
    task.events.add(
      await _sign(
        task,
        TaskEvent.create(
          TaskEventKind.given,
          me,
          self.name,
          device: self.deviceId,
        ),
      ),
    );
    await tasks.put(task);
    for (final c in cases) {
      final pack = packed[c.caseKey];
      if (pack == null || pack.paths.isEmpty) continue;
      packages.sources['${task.id}|${c.caseKey}'] = pack.paths;
      // To each device of each it is given to, this person's others too.
      for (final id in _devicesOf(to)) {
        packages.pending['${task.id}|${c.caseKey}|$id'] = pack.paths;
      }
    }
    await packages.save();
    notifyListeners();
    unawaited(_shareTask(task).then((_) => _sendPackages(task)));
    return null;
  }

  /// A task's cases to those it is given to who are on the network now.
  Future<void> _sendPackages(OfficeTask task, {String? only}) async {
    for (final key in packages.pending.keys.toList()) {
      final parts = taskDeliveryOf(key);
      if (parts == null) continue;
      final (taskId, caseKey, device) = parts;
      if (taskId != task.id || (only != null && device != only)) continue;
      // A case only to one it is still given to, still of the office, and
      // of a task still on: one taken back sends nothing more.
      if (!task.open ||
          !task.assignees.containsKey(ledger.personOf(device)) ||
          ledger.member(device) == null) {
        packages.pending.remove(key);
        await packages.save();
        continue;
      }
      final peer = _peers[device];
      if (peer == null || !peer.online) continue;
      // Never as an older Folio made it, its notes in it.
      final prepare = prepareTaskFiles;
      if (prepare != null && !await prepare(packages.pending[key]!, caseKey)) {
        continue;
      }
      final paths = packages.pending[key];
      if (paths == null) continue;
      // The same id for the same files, so that one cut off goes on where
      // it stopped, and none is written twice; others, once made anew.
      final marks = <String>[];
      for (final path in paths) {
        final st = await File(path).stat();
        marks.add('$path|${st.size}|${st.modified.millisecondsSinceEpoch}');
      }
      final id = sha256
          .convert(utf8.encode([key, ...marks].join('\n')))
          .toString()
          .substring(0, 32);
      if (!_sending.add(id)) continue;
      try {
        // On its way, or refused there: not pressed on them.
        if (transfers.any(
          (t) =>
              t.id == id && (!t.finished || t.state == TransferState.declined),
        )) {
          continue;
        }
        transfers.removeWhere((t) => t.id == id);
        await send(
          peer,
          paths,
          id: id,
          meta: {'gorev': task.id, 'dosya': caseKey},
        );
      } finally {
        _sending.remove(id);
      }
    }
  }

  /// What came of a task's case here.
  ReceivedCase? receivedCase(OfficeTask task, String caseKey) =>
      packages.received(task.id, caseKey);

  /// Something done in a task by this device: said to the others in it.
  Future<String?> act(
    OfficeTask task,
    TaskEventKind kind, {
    String text = '',
    int? percent,
    String? itemId,
    List<String> files = const [],
  }) async {
    final self = _self;
    if (self == null) return 'Önce büro ağına katılın.';
    if ((kind == TaskEventKind.returned || kind == TaskEventKind.cancelled) &&
        text.trim().isEmpty) {
      return 'Nedenini yazın.';
    }
    final ok = await tasks.add(
      task,
      await _sign(
        task,
        TaskEvent.create(
          kind,
          me,
          self.name,
          device: self.deviceId,
          text: text.trim(),
          percent: percent,
          itemId: itemId,
          files: files,
          after: task.last?.at,
        ),
      ),
    );
    if (!ok) return 'Bunu bu görevde yapamazsınız.';
    notifyListeners();
    unawaited(_shareTask(task));
    return null;
  }

  Future<TaskEvent> _sign(OfficeTask task, TaskEvent e) async =>
      e.signed(await _identity!.signAsDevice(_signed(task, e)));

  static List<int> _signed(OfficeTask task, TaskEvent e) =>
      e.signedOf(task.id, e.kind == TaskEventKind.given ? task.terms : '');

  /// The member's device key, from the office's ledger: what a step or a
  /// message is checked against.
  /// [device] wrote it, a device of the person [by], by its signature.
  Future<bool> _byMember(
    String by,
    String device,
    List<int> data,
    String signature,
  ) async {
    final writer = ledger.member(device);
    if (writer == null || writer.person != by) return false;
    return OfficeIdentity.signedBy(writer.publicKey, data, signature);
  }

  bool _mayCreate(OfficeTask t) =>
      t.assignees.keys.every((to) => _mayGiveFrom(t.by, to));

  Future<bool> _taskAuthentic(OfficeTask task, TaskEvent e) =>
      _byMember(e.by, e.device, _signed(task, e), e.signature);

  Future<bool> _messageAuthentic(String chatId, ChatMessage m) =>
      _byMember(m.by, m.device, m.signedOf(chatId), m.signature);

  /// Who may see [task]: those in it and the managers, while members.
  bool _maySee(OfficeTask task, String deviceId) =>
      ledger.member(deviceId) != null &&
      (task.people.contains(ledger.personOf(deviceId)) ||
          ledger.isManager(deviceId));

  /// Who may read [chat]: its members, or all for a broadcast, while
  /// members of the office; one taken off it hears no more.
  bool _mayHear(Chat chat, String deviceId) =>
      ledger.member(deviceId) != null &&
      (chat.kind == ChatKind.broadcast ||
          chat.members.containsKey(ledger.personOf(deviceId)));

  Future<void> _shareTask(OfficeTask task) async {
    // Those in it, and the office's managers, who see all of its work.
    final to = {
      for (final id in _devicesOf(task.people))
        if (_maySee(task, id)) id,
      for (final m in ledger.members)
        if (m.role == OfficeRole.manager) m.deviceId,
    }..remove(_self?.deviceId);
    for (final id in to) {
      final peer = _peers[id];
      if (peer != null && peer.online) {
        await _syncTask(peer, task);
      }
    }
  }

  /// Whether [peer] was reached.
  Future<bool> _syncTask(OfficePeer peer, OfficeTask task) async {
    final identity = _identity, host = peer.host;
    final trusted = await _trustedFor(peer);
    if (identity == null || host == null || trusted == null) return false;
    // Until it answers: a step taken while this goes is owed anew.
    (_owedTasks[peer.deviceId] ??= {}).remove(task.id);
    try {
      final ch = await OfficeChannel.open(
        identity: identity,
        peer: trusted,
        host: host,
        port: peer.port,
      );
      unawaited(_metOwn(ch));
      final Map<String, Object?> m;
      try {
        final reply = ch.messages.first.timeout(const Duration(seconds: 10))
          ..ignore();
        await ch.send({'t': 'gorev', 'gorev': task.toJson()});
        m = await reply;
      } finally {
        await ch.close();
      }
      final theirs = OfficeTask.fromJson(m['gorev']);
      if (theirs != null &&
          await tasks.merge(
            theirs,
            from: ledger.personOf(peer.deviceId),
            added: (e) => _taskMoved(theirs.id, e),
            authentic: _taskAuthentic,
            mayCreate: _mayCreate,
            own: ch.vouched && ledger.personOf(peer.deviceId) == me,
          )) {
        notifyListeners();
      }
      return true;
    } catch (_) {
      (_owedTasks[peer.deviceId] ??= {}).add(task.id);
      return false;
    }
  }

  /// Something another member wrote, for the notifications to tell.
  void Function(Chat chat, ChatMessage message)? onMessage;

  /// Something another member did in a task.
  void Function(OfficeTask task, TaskEvent event)? onTaskEvent;

  void _messageCame(String chatId, ChatMessage m) {
    final c = chats.of(chatId);
    // A correction is no new message: nothing is told of it.
    if (c != null && m.by != me && !m.isCorrection) onMessage?.call(c, m);
  }

  void _taskMoved(String taskId, TaskEvent e) {
    // Read after it is kept: the callback comes while it is being added.
    scheduleMicrotask(() {
      final t = tasks.of(taskId);
      if (t != null && e.by != me) onTaskEvent?.call(t, e);
    });
  }

  /// A talk was opened and read: its count in the menus goes.
  Future<void> markRead(Chat chat) async {
    await chats.markRead(chat);
    notifyListeners();
  }

  /// This device's person, as the device they were taken in with.
  OfficeMember? get _me => ledger.member(me);

  /// The private talk with [deviceId]'s person, made if there is none yet.
  Future<Chat?> privateChat(String deviceId) async {
    final me = _me, them = ledger.member(ledger.personOf(deviceId));
    if (me == null || them == null) return null;
    final id = Chat.privateId(me.deviceId, them.deviceId);
    final kept = chats.of(id);
    if (kept != null) {
      // Only the very talk of the two, never one set up under its id.
      final pair = kept.members.keys.toSet();
      return kept.kind == ChatKind.private &&
              pair.length == 2 &&
              pair.containsAll([me.deviceId, them.deviceId])
          ? kept
          : null;
    }
    final chat = Chat(
      id: id,
      kind: ChatKind.private,
      by: me.deviceId,
      members: {me.deviceId: me.name, them.deviceId: them.name},
    );
    await chats.put(chat);
    notifyListeners();
    return chat;
  }

  Future<Chat?> groupChat(String name, List<String> deviceIds) async {
    final me = _me;
    if (me == null) return null;
    final chat = Chat(
      id: Chat.newId(),
      kind: ChatKind.group,
      by: me.deviceId,
      name: name.trim(),
      members: {
        me.deviceId: me.name,
        for (final id in deviceIds) id: ledger.member(id)?.name ?? '',
      },
    );
    await chats.put(chat);
    notifyListeners();
    unawaited(_shareChat(chat));
    return chat;
  }

  /// The office's announcements: only managers write in it.
  Future<Chat?> broadcastChat() async {
    final me = _me, office = ledger.officeId;
    if (me == null || office == null) return null;
    final id = 'duyuru-${office.substring(0, 16)}';
    final kept = chats.of(id);
    if (kept != null) return kept;
    if (me.role != OfficeRole.manager) return null;
    final chat = Chat(
      id: id,
      kind: ChatKind.broadcast,
      by: me.deviceId,
      name: '${ledger.officeName} · duyurular',
      members: {for (final m in ledger.people) m.deviceId: m.name},
    );
    await chats.put(chat);
    notifyListeners();
    return chat;
  }

  bool mayWrite(Chat chat) => chat.kind == ChatKind.broadcast
      ? ledger.isManager(_self?.deviceId ?? '')
      : chat.members.containsKey(me);

  /// Sends words and files in a talk; the files go to each member on the
  /// network now, and to the others when they come on it.
  Future<String?> post(
    Chat chat, {
    String text = '',
    List<String> files = const [],
    int? voiceSeconds,
  }) async {
    final self = _self;
    if (self == null) return 'Önce büro ağına katılın.';
    if (!mayWrite(chat)) return 'Bu konuşmaya yalnız yöneticiler yazabilir.';
    if (text.trim().isEmpty && files.isEmpty) return null;
    final id = Chat.newId();
    // Kept, the message's own: what it sends to a device that is away
    // may be long after the picker's copy is gone, or the file moved.
    final kept = <String>[];
    if (files.isNotEmpty) {
      // Beside the office's own settings: Folio's data folder.
      final dir = await Directory(
        p.join((await _settingsFile()).parent.path, 'mesaj-ekleri', id),
      ).create(recursive: true);
      final names = <String>{};
      for (final f in files) {
        // Two files of one name from two folders: the second is named
        // apart, not written over the first.
        var name = p.basename(f);
        for (var n = 2; !names.add(name.toLowerCase()); n++) {
          name = '${p.basenameWithoutExtension(f)} ($n)${p.extension(f)}';
        }
        final copy = p.join(dir.path, name);
        await File(f).copy(copy);
        kept.add(copy);
      }
    }
    files = kept;
    final attachments = <ChatAttachment>[
      for (final f in files)
        ChatAttachment(
          name: p.basename(f),
          size: await File(f).length(),
          kind: voiceSeconds != null
              ? AttachmentKind.voice
              : ChatAttachment.kindOf(f),
          seconds: voiceSeconds,
        ),
    ];
    final unsigned = ChatMessage(
      id: id,
      by: me,
      device: self.deviceId,
      byName: self.name,
      at: DateTime.now(),
      text: text.trim(),
      attachments: attachments,
    );
    final m = unsigned.signed(
      await _identity!.signAsDevice(unsigned.signedOf(chat.id)),
    );
    final to = _audience(chat);
    await chats.add(
      chat,
      m,
      waiting: to,
      files: {
        for (var i = 0; i < files.length; i++) attachments[i].name: files[i],
      },
    );
    notifyListeners();
    unawaited(_shareChat(chat));
    return null;
  }

  /// [original], one of this person's own messages, corrected to [text],
  /// or [delete]d: a signed message of its own that every device in the
  /// talk applies (see [Chat.ordered]). Files already sent stay where they
  /// came; the talk no longer shows them.
  Future<String?> correct(
    Chat chat,
    ChatMessage original, {
    String text = '',
    bool delete = false,
  }) async {
    final self = _self;
    if (self == null) return 'Önce büro ağına katılın.';
    if (original.by != me) {
      return 'Yalnız kendi mesajınızı değiştirebilirsiniz.';
    }
    if (!delete && text.trim().isEmpty) return 'Mesajı boş bırakmayın; silin.';
    final unsigned = ChatMessage(
      id: Chat.newId(),
      by: me,
      device: self.deviceId,
      byName: self.name,
      at: DateTime.now(),
      text: delete ? '' : text.trim(),
      replaces: original.id,
      deleted: delete,
    );
    final m = unsigned.signed(
      await _identity!.signAsDevice(unsigned.signedOf(chat.id)),
    );
    await chats.add(chat, m, waiting: _audience(chat));
    if (delete) {
      // Taken back: its files go nowhere more, not even to one away now.
      await chats.dropPending(original.id);
      for (final t in [...transfers]) {
        if (t.outgoing && !t.finished && t.meta['mesaj'] == original.id) {
          t.stop('Mesaj silindi.');
        }
      }
    }
    notifyListeners();
    unawaited(_shareChat(chat));
    return null;
  }

  /// The devices a talk goes to: every device of its people, this
  /// person's others too, while they are of the office.
  Set<String> _audience(Chat chat) => {
    ...(chat.kind == ChatKind.broadcast
        ? {for (final m in ledger.members) m.deviceId}
        : _devicesOf(chat.members.keys).where((id) => _mayHear(chat, id))),
  }..remove(_self?.deviceId);

  Future<void> _shareChat(Chat chat) async {
    for (final id in _audience(chat)) {
      final peer = _peers[id];
      if (peer != null && peer.online) await _syncChat(peer, chat);
    }
  }

  Future<void> _syncChat(OfficePeer peer, Chat chat) async {
    final identity = _identity, host = peer.host;
    final trusted = await _trustedFor(peer);
    if (identity == null || host == null || trusted == null) return;
    try {
      // The newest first, a page at a time; then what the other says it
      // lacks, until neither lacks any. An older Folio says nothing of it,
      // and gives its whole talk at once.
      final sent = <String>{};
      var wanted = [...chat.messages];
      for (var round = 0; round < 500; round++) {
        final page = chatPage(wanted);
        final ch = await OfficeChannel.open(
          identity: identity,
          peer: trusted,
          host: host,
          port: peer.port,
        );
        unawaited(_metOwn(ch));
        final Map<String, Object?> m;
        try {
          final reply = ch.messages.first.timeout(const Duration(seconds: 10))
            ..ignore();
          await ch.send({
            't': 'sohbet',
            'sohbet': chat.toJson(part: page),
            'var': _chatIds(chat),
          });
          m = await reply;
        } finally {
          await ch.close();
        }
        final theirs = Chat.fromJson(m['sohbet']);
        final came =
            theirs != null &&
            await chats.merge(
              theirs,
              from: ledger.personOf(peer.deviceId),
              mayBroadcast: ledger.isManager,
              added: (msg) => _messageCame(theirs.id, msg),
              authentic: _messageAuthentic,
              me: me,
            );
        sent.addAll([for (final msg in page) msg.id]);
        final lacks = m['eksik'] is List
            ? {for (final id in m['eksik'] as List) '$id'}
            : null;
        await _wordsReached(peer, chat, {
          for (final id in lacks == null ? sent : _chatIds(chat).toSet())
            if (lacks == null || !lacks.contains(id)) id,
        });
        if (came) notifyListeners();
        if (lacks == null) break;
        wanted = [
          for (final msg in chat.messages)
            if (lacks.contains(msg.id) && !sent.contains(msg.id)) msg,
        ];
        if (wanted.isEmpty && !(m['dahasi'] == true && came)) break;
      }
    } catch (_) {
      // Not reached, though it seemed there: tried again when next heard.
      _ledgerSynced.remove(peer.deviceId);
    }
    await _sendPending(peer, chat);
  }

  /// How many of [chat]'s people [m], this device's words, reached on none
  /// of their devices yet.
  int notReached(Chat chat, ChatMessage m) {
    final left = chats.pending[m.id];
    if (left == null || m.device != _self?.deviceId) return 0;
    final by = <String, bool>{};
    for (final id in _audience(chat)) {
      final person = ledger.personOf(id);
      if (person == me) continue;
      by[person] = (by[person] ?? true) && left.contains(id);
    }
    return by.values.where((waits) => waits).length;
  }

  /// The ids of [chat]'s messages, said to the other device so that it
  /// gives what is not among them; the newest, of a talk of tens of
  /// thousands.
  static List<String> _chatIds(Chat chat) {
    const most = 18000;
    final ids = [for (final m in chat.messages) m.id];
    return ids.length <= most ? ids : ids.sublist(ids.length - most);
  }

  /// [ids] of [chat] are on [peer]: this device's words, with no files
  /// still to go, wait for it no more.
  Future<void> _wordsReached(
    OfficePeer peer,
    Chat chat,
    Set<String> ids,
  ) async {
    for (final m in [...chat.messages]) {
      if (m.attachments.isEmpty &&
          ids.contains(m.id) &&
          (chats.pending[m.id]?.contains(peer.deviceId) ?? false)) {
        await chats.delivered(m.id, peer.deviceId);
      }
    }
  }

  /// This device's files of [chat] that have not yet reached [peer]. A copy
  /// is gone through: a message written while a file is on its way joins
  /// the talk meanwhile. One on its way already is not sent twice; each
  /// goes under the same transfer id every time, so that a cut-off one
  /// goes on where it stopped.
  Future<void> _sendPending(OfficePeer peer, Chat chat) async {
    for (final msg in [...chat.messages]) {
      final left = chats.pending[msg.id];
      if (msg.device != _self?.deviceId ||
          left == null ||
          !left.contains(peer.deviceId)) {
        continue;
      }
      // Taken back meanwhile, or the device no longer of the talk: its
      // files do not go, and it waits for them no more.
      if (chats.takenBack(chat, msg)) {
        await chats.dropPending(msg.id);
        continue;
      }
      if (!_mayHear(chat, peer.deviceId)) {
        await chats.delivered(msg.id, peer.deviceId);
        continue;
      }
      if (msg.attachments.isEmpty) continue;
      final paths = [
        for (final a in msg.attachments) chats.fileOf(msg.id, a.name),
      ];
      // Every file of it, or none: a message is not delivered in part.
      if (paths.isEmpty ||
          paths.any((f) => f == null || !File(f).existsSync())) {
        continue;
      }
      final id = sha256
          .convert(utf8.encode('${msg.id}|${peer.deviceId}'))
          .toString()
          .substring(0, 32);
      // Taken before the first wait: a second call meanwhile sends none.
      if (!_sending.add(id)) continue;
      if (transfers.any((t) => t.id == id && !t.finished)) {
        _sending.remove(id);
        continue;
      }
      try {
        await send(
          peer,
          [for (final f in paths) f!],
          id: id,
          meta: {'sohbet': chat.id, 'mesaj': msg.id},
        );
      } finally {
        _sending.remove(id);
      }
    }
  }

  /// Device → the tasks whose last word did not reach it, though it seemed
  /// to be there: tried again with the files. Not kept: at the next start
  /// every task is gone through as each device is heard.
  final _owedTasks = <String, Set<String>>{};

  /// The transfers of talks' files being set out now, by id.
  final _sending = <String>{};

  /// Every file of this device's still waiting for a device on the
  /// network, sent again: not only when a device is heard anew, which a
  /// phone that never seemed to leave is not.
  Future<void> _retryPending() async {
    if (_retrying) return;
    _retrying = true;
    try {
      for (final MapEntry(key: id, value: owed) in {..._owedTasks}.entries) {
        final peer = _peers[id];
        if (peer == null || !peer.online || peer.host == null) continue;
        for (final taskId in {...owed}) {
          final task = tasks.of(taskId);
          if (task == null || !_maySee(task, id)) {
            owed.remove(taskId);
          } else if (!await _syncTask(peer, task)) {
            // Not there now: the rest with it, next time.
            break;
          }
        }
      }
      for (final taskId in {
        for (final k in packages.pending.keys) ?taskDeliveryOf(k)?.$1,
      }) {
        final task = tasks.of(taskId);
        if (task != null) await _sendPackages(task);
      }
      for (final c in chats.all) {
        final waiting = {for (final m in c.messages) ...?chats.pending[m.id]};
        for (final id in waiting) {
          final peer = _peers[id];
          if (peer == null || !peer.online || peer.host == null) continue;
          if (!_audience(c).contains(id)) continue;
          // The talk first, then its files: a file is taken for a message
          // only where the message is known.
          await _syncChat(peer, c);
        }
      }
    } catch (_) {
    } finally {
      _retrying = false;
    }
  }

  bool _retrying = false;
  Timer? _retryTimer;

  /// What waits sent again now: Folio back in sight on a phone, whose
  /// timers stood still while it was away.
  Future<void> retryPending() => _retryPending();

  /// Every talk shared with [peer], when it comes on the network.
  Future<void> _syncChats(OfficePeer peer) async {
    for (final c in chats.all) {
      if (_audience(c).contains(peer.deviceId)) await _syncChat(peer, c);
    }
  }

  /// Every task shared with [peer], when it comes on the network.
  Future<void> _syncTasks(OfficePeer peer) async {
    for (final t in tasks.all) {
      if (_maySee(t, peer.deviceId)) {
        await _syncTask(peer, t);
      }
      if (t.by == me) await _sendPackages(t, only: peer.deviceId);
    }
  }

  Future<String?> foundOffice(String name) async {
    final identity = _identity, self = _self;
    if (identity == null || self == null) return 'Önce büro ağına katılın.';
    if (name.trim().isEmpty) return 'Büronun adını yazın.';
    // An office is seen by its name: open to it before it is founded.
    if (!officeOpen) await openToOffice(true);
    await ledger.found(identity, _self ?? self, name);
    notifyListeners();
    return null;
  }

  Future<String?> admit(String deviceId, OfficeRole role) async {
    final identity = _identity;
    final known = _knownDevices[deviceId];
    if (identity == null || known == null) {
      return 'Önce cihazı kodla tanıyın.';
    }
    return _after(await ledger.admit(identity, known, role));
  }

  Future<String?> setRole(String deviceId, OfficeRole role) async {
    final identity = _identity;
    if (identity == null) return 'Önce büro ağına katılın.';
    return _after(await ledger.setRole(identity, deviceId, role));
  }

  /// Lets [deviceId]'s person see the clients' money, or no longer.
  Future<String?> setMoney(String deviceId, bool open) async {
    final identity = _identity;
    if (identity == null) return 'Önce büro ağına katılın.';
    return _after(await ledger.setMoney(identity, deviceId, open));
  }

  /// The founder's recovery code, new; null when this is not the founder.
  Future<String?> makeRecovery() async {
    final identity = _identity;
    if (identity == null) return null;
    final code = await ledger.makeRecovery(identity);
    if (code != null) {
      notifyListeners();
      unawaited(_shareLedger());
    }
    return code;
  }

  /// Comes into the office as its founder, by the recovery code.
  Future<String?> recoverFounder(String code) async {
    final identity = _identity, self = _self;
    if (identity == null || self == null) return 'Önce büro ağına katılın.';
    final error = await ledger.recover(identity, self, code);
    if (error == null) {
      notifyListeners();
      unawaited(_shareLedger());
    }
    return error;
  }

  Future<String?> removeMember(String deviceId) async {
    final identity = _identity;
    if (identity == null) return 'Önce büro ağına katılın.';
    // A person let go of goes with every device of theirs: each told now,
    // before the ledger forgets which they were.
    final person = ledger.personOf(deviceId);
    final devices = person == deviceId
        ? {deviceId, ...ledger.devicesOf(person)}
        : {deviceId};
    final error = await ledger.remove(identity, deviceId);
    if (error == null) {
      final gone = {
        for (final d in devices)
          if (ledger.member(d) == null) d,
      };
      // What was still to go to them does not.
      packages.pending.removeWhere(
        (key, _) => gone.contains(taskDeliveryOf(key)?.$3),
      );
      await packages.save();
      for (final d in gone) {
        await chats.dropPendingFor(d);
      }
      for (final t in [...transfers]) {
        if (t.outgoing && !t.finished && gone.contains(t.peer.deviceId)) {
          t.stop('Büro üyeliği sona erdi.');
        }
      }
    }
    return _after(error);
  }

  Future<String?> _after(String? error) async {
    notifyListeners();
    if (error == null) unawaited(_shareLedger());
    return error;
  }

  /// The user took an offer: if it is cut off, it goes on unasked.
  Future<void> acceptOffer(OfficeTransfer t) async {
    _accepted.add(t.id);
    await t.accept();
  }

  Future<void> _knownNow(KnownDevice device) async {
    await _known.remember(device);
    await _loadKnown();
    notifyListeners();
  }

  /// A device known by a code (or a QR): let in again though forgotten
  /// before.
  Future<void> _pairedNow(KnownDevice device) async {
    await _known.unforget(device.deviceId);
    _forgotten.remove(device.deviceId);
    await _knownNow(device);
  }

  /// The devices the user forgot here: not met as own again but by a code.
  Set<String> _forgotten = {};

  Future<void> _loadKnown() async {
    _forgotten = await _known.forgottenIds();
    _knownDevices = {for (final d in await _known.all()) d.deviceId: d};
    _places = await _known.places();
  }

  /// The one port Folio listens on, so that a firewall needs one rule
  /// for it (`sudo ufw allow 47900/tcp`); another when it is taken.
  static const port = 47900;

  static Future<ServerSocket> _bindServer() async {
    try {
      return await ServerSocket.bind(
        InternetAddress.anyIPv6,
        port,
        v6Only: false,
      );
    } on SocketException {
      return ServerSocket.bind(InternetAddress.anyIPv6, 0, v6Only: false);
    }
  }

  /// The port this Folio listens on now: [port], or another when that
  /// was taken.
  int get listeningPort => _server?.port ?? port;

  /// The rules that let the person's phone and the office in on [at], as
  /// the administrator types them (OfficeFirewall.rules).
  static List<String> firewallRules(int at, {String? kind}) =>
      OfficeFirewall.rules(at, kind: kind);

  /// Whether this computer's firewall keeps the person's other devices out
  /// of Folio on [at]: ufw or firewalld on Linux, the network's rules on
  /// Windows, the application firewall on a Mac (OfficeFirewall).
  static Future<bool> firewallBlocks({int at = port}) =>
      OfficeFirewall.blocks(at: at);

  /// "İzin ver": the system's own window for the administrator, then the
  /// rules for [at]. True when they were added.
  static Future<bool> openFirewall({int at = port}) =>
      OfficeFirewall.open(at: at);

  int _silent = 0;

  /// A talk another Folio opened: knowing by a code, for now; what is
  /// sent to a known device comes in the next step (docs/buro.md, Aktarım).
  void _opened(Socket socket) {
    // Talks not yet begun are few and short: one that says nothing is let
    // go, and a crowd of them is not let in.
    if (_silent >= 32) {
      socket.destroy();
      return;
    }
    _silent++;
    final link = OfficeLink(socket);
    late final StreamSubscription<Map<String, Object?>> first;
    var heard = false;
    final quiet = Timer(const Duration(seconds: 20), () {
      if (heard) return;
      heard = true;
      _silent--;
      unawaited(first.cancel());
      unawaited(link.close());
    });
    first = link.messages.listen(
      (m) {
        if (heard) return;
        heard = true;
        _silent--;
        quiet.cancel();
        unawaited(first.cancel());
        final identity = _identity, self = _self;
        if (m['t'] == 'canlidavet') {
          _invited(link, m);
          return;
        }
        if (m['t'] == 'hello' && identity != null) {
          unawaited(_talk(link, m, identity));
          return;
        }
        if (m['t'] != 'pair' || identity == null || self == null) {
          unawaited(link.close());
          return;
        }
        if (_pairingBusy) {
          link.send({'t': 'busy'});
          unawaited(link.close());
          return;
        }
        if (m['misafir'] == true) {
          // A guest: only one this Folio invited, for the document that
          // invited it, while it takes guests; known in memory alone.
          if (!_guestsOpen) {
            link.send({'t': 'reject'});
            unawaited(link.close());
            return;
          }
          // Told to the document taking guests now alone: if another takes
          // them meanwhile, this one is not let in.
          final owner = _guestOwner, told = _onGuest;
          final watch = _onGuestPairing;
          late final OfficePairing asking;
          asking = OfficePairing.answer(
            link: link,
            first: m,
            identity: identity,
            self: self,
            onKnown: (d) async {
              if (!_guestsOpen ||
                  !identical(_guestOwner, owner) ||
                  !identical(_invitedGuests[d.deviceId], owner)) {
                asking.reject();
                return;
              }
              final grant = _guestGrant(d);
              _guests[d.deviceId] = grant;
              // Reached where it paired from, if not yet seen announced.
              final at = asking.other;
              if (_peers[d.deviceId]?.host == null &&
                  at?.host != null &&
                  (at?.port ?? 0) > 0) {
                _peers[d.deviceId] = at!;
              }
              told?.call(grant, asking.guestName, asking.guestOffice);
            },
          );
          if (asking.finished) return;
          // Its id is its key's: one not invited is turned away.
          final from = asking.other?.deviceId;
          if (from == null || !identical(_invitedGuests[from], owner)) {
            asking.reject();
            return;
          }
          _pairing = asking;
          _letGo(asking);
          _guestAsking = asking;
          // Invited from here: the code is shown on both screens, and the
          // guest's joining is the one confirming waited for.
          void step() {
            if (asking.state == PairingState.code) asking.confirm();
            if (!asking.finished) return;
            asking.removeListener(step);
            if (identical(_guestAsking, asking)) _guestAsking = null;
            if (identical(_invitedGuests[from], owner)) {
              _invitedGuests.remove(from);
            }
          }

          asking.addListener(step);
          watch?.call(from, asking);
          step();
          return;
        }
        final invite = m['davet'] != null ? _invite : null;
        final pairing = OfficePairing.answer(
          link: link,
          first: m,
          identity: identity,
          self: self,
          onKnown: _pairedNow,
          invite: invite,
        );
        _pairing = pairing;
        _watchPairing(pairing);
        if (pairing.finished) return;
        if (pairing.byQr) {
          // A QR is good for one phone.
          _invite = null;
          qrPairing.value = pairing;
        } else {
          incoming.value = pairing;
        }
      },
      onDone: () {
        if (heard) return;
        heard = true;
        _silent--;
        quiet.cancel();
      },
    );
  }

  /// Joins again if the user had joined before; at Folio's start. Else,
  /// while others may invite it to a live document, on the network for
  /// that alone.
  Future<void> resume() async {
    if (await _wanted()) {
      await join();
    } else if (_invitable) {
      _quiet = true;
      await join(remember: false);
    }
  }

  /// Whether a Folio that is no office's nor the person's may invite this
  /// one to a document shared live (Ayarlar ▸ Editör): announced by the
  /// lawyer's name for it. On unless the user turned it off.
  bool get invitable => _invitable;
  bool _invitable = true;

  /// Invitable or not from now on, and so at the next start.
  Future<void> setInvitable(bool on) async {
    if (_invitable == on) return;
    _invitable = on;
    await _rememberInvitable();
    if (on && !_joined && !_starting) {
      _quiet = true;
      await join(remember: false);
    } else {
      await _serial(_announceAgain);
      if (!on) liveInvite.value = null;
      await _maybeQuiet();
    }
    notifyListeners();
  }

  /// Seen by the office (by name, on its list), not only by this person's
  /// own devices: chosen on the office's page, or a member of one. Keeping
  /// one's own devices alike is no office: a lawyer alone with two devices
  /// is announced with no name, on no one else's list.
  bool get officeOpen => _officeOpen || inOffice;

  /// Whether this device is of an office: not only holding its ledger.
  bool get inOffice => ledger.isOf(me);
  bool _officeOpen = false;

  Future<bool> _wanted() async {
    try {
      final file = await _settingsFile();
      if (!await file.exists()) return false;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return false;
      _officeOpen = json['buro'] == true;
      _invitable = json['davet'] != false;
      return json['gorun'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _remember(bool joined) async {
    try {
      final file = await _settingsFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({'gorun': joined, 'buro': _officeOpen, 'davet': _invitable}),
      );
    } catch (_) {}
  }

  /// [invitable] kept, what else was kept left as it was.
  Future<void> _rememberInvitable() async {
    try {
      final file = await _settingsFile();
      var json = <String, Object?>{};
      if (await file.exists()) {
        final read = jsonDecode(await file.readAsString());
        if (read is Map) json = read.cast<String, Object?>();
      }
      json['davet'] = _invitable;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(json));
    } catch (_) {}
  }

  /// The office's page: seen by the office, by name; or, [open] false,
  /// by this person's own devices alone, with no name.
  Future<void> openToOffice(bool open) async {
    _officeOpen = open;
    // The user's own choice: not let go when a live document's guests go.
    _quiet = false;
    if (!_joined) {
      await join();
    } else {
      await _remember(true);
      await rename();
    }
    notifyListeners();
  }

  /// Why this Folio could not announce itself or look for the others on
  /// the network (mDNS) at its last joining; null when it could.
  String? discoveryError;

  /// Announces this Folio and starts looking for the others.
  Future<void> join({bool remember = true}) {
    if (remember) _quiet = false;
    // After a leaving or a quiet closing under way, not beside it.
    return _serial(() => _join(remember));
  }

  Future<void> _join(bool remember) async {
    if (_joined || _starting) {
      // Joined, or joining, for a live document alone: kept from now on.
      if (remember && _joined) await _remember(true);
      if (remember && _starting) _rememberWhenJoined = true;
      return;
    }
    _starting = true;
    _error = null;
    discoveryError = null;
    if (kDebugMode) debugPrint('Büro ağı: katılıyor');
    notifyListeners();
    try {
      _identity ??= await OfficeIdentity.load();
      await _loadKnown();
      await ledger.load();
      await tasks.load();
      await chats.load();
      await packages.load();
      // Where the others will reach this Folio; what is said there comes in
      // the next step (docs/buro.md, Aktarım), till then it hangs up.
      // Both families: the others may find this one by either address.
      _server = await _bindServer();
      _server!.listen(_opened);
      _self = await _describe(_identity!, _server!.port);
      OfficeChannel.me = _about(_self!);
      // Announcing and looking (mDNS: avahi on Linux, NSD on Android) may
      // fail where the system's service is off or the network drops
      // multicast. Not the end of joining: the QR and the addresses kept
      // reach one's own devices without them.
      try {
        await _announce(_self!).timeout(const Duration(seconds: 10));
      } catch (e) {
        discoveryError = '$e';
        unawaited(RemoteLog.note('ağ duyurusu açılamadı: $e'));
      }
      try {
        await _look().timeout(const Duration(seconds: 10));
      } catch (e) {
        discoveryError = '$e';
        unawaited(RemoteLog.note('ağ taraması açılamadı: $e'));
      }
      _joined = true;
      _retryTimer?.cancel();
      _retryTimer = Timer.periodic(const Duration(seconds: 45), (_) {
        unawaited(_retryPending());
        unawaited(_keepOwnByAddress());
      });
      unawaited(_keepOwnByAddress());
      if (remember || _rememberWhenJoined) {
        _quiet = false;
        await _remember(true);
      }
      if (kDebugMode) {
        debugPrint('Büro ağı: katıldı, ${_self!.device}:${_self!.port}');
      }
    } catch (e) {
      _error = '$e';
      if (kDebugMode) debugPrint('Büro ağı: katılınamadı: $e');
      await _close();
    } finally {
      _starting = false;
      _rememberWhenJoined = false;
      notifyListeners();
    }
  }

  /// Stops announcing and looking; Folio will not join at its next start.
  Future<void> leave() {
    _ownSoon?.cancel();
    _quiet = false;
    return _serial(() async {
      await _close();
      _joined = false;
      _peers.clear();
      await _remember(false);
      notifyListeners();
    });
  }

  /// Announces again with the profile's name, after it was changed.
  Future<void> rename() => _serial(_rename);

  Future<void> _rename() async {
    final identity = _identity, server = _server;
    if (!_joined || identity == null || server == null) return;
    // Nothing was announced (a test's listening): nothing to say again.
    if (_broadcast == null) return;
    final next = await _describe(identity, server.port);
    if (next.name == _self?.name && next.device == _self?.device) return;
    await _broadcast?.stop();
    _self = next;
    await _announce(next);
    notifyListeners();
  }

  Future<OfficePeer> _describe(OfficeIdentity identity, int port) async {
    var name = '';
    try {
      name = (await LawyerProfile.load()).lawyer?.titled ?? '';
    } catch (_) {}
    final platform = OfficePlatform.of(
      platformName ?? Platform.operatingSystem,
    );
    var device = '';
    try {
      device = Platform.localHostname;
    } catch (_) {}
    if (device.isEmpty || device == 'localhost') {
      device = platform.phone ? '${platform.label} telefon' : platform.label;
    }
    // Not open to the office: nothing of the person said to the network,
    // only what lets this person's own devices know it.
    // Taking guests, or to be invited: named, that the other knows whom
    // it invites, or who invites it.
    final open = officeOpen || _guestsOpen || _invitable;
    return OfficePeer(
      deviceId: identity.deviceId,
      userId: identity.userId,
      name: open ? name : '',
      device: open ? device : '',
      platform: platform,
      port: port,
      live: _guestsOpen,
      invitable: _invitable,
      office: officeOpen,
    );
  }

  Future<void> _announce(OfficePeer self) async {
    final broadcast = BonsoirBroadcast(
      printLogs: false,
      service: BonsoirService(
        // The device's id: unique on the network, and nothing of the person.
        name: 'folio-${self.deviceId}',
        type: OfficePeer.type,
        port: self.port,
        attributes: self.attributes,
      ),
    );
    await broadcast.initialize();
    await broadcast.start();
    _broadcast = broadcast;
  }

  Future<void> _look() async {
    final discovery = BonsoirDiscovery(printLogs: false, type: OfficePeer.type);
    await discovery.initialize();
    _events = discovery.eventStream?.listen((event) => _seen(discovery, event));
    await discovery.start();
    _discovery = discovery;
  }

  void _seen(BonsoirDiscovery discovery, BonsoirDiscoveryEvent event) {
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent(:final service):
        // Found is only its name; what it says comes when it is resolved.
        try {
          discovery.serviceResolver.resolveService(service);
        } catch (_) {}
      case BonsoirDiscoveryServiceResolvedEvent(:final service) ||
          BonsoirDiscoveryServiceUpdatedEvent(:final service):
        final heard = OfficePeer.fromAnnouncement(
          service.attributes,
          host: service.hostAddresses.firstOrNull ?? service.hostname,
          port: service.port,
        );
        if (heard != null) {
          _byAddress.remove(heard.deviceId);
          _found(heard);
        }
      case BonsoirDiscoveryServiceLostEvent(:final service):
        _lost(
          service.attributes['id'] ?? service.name.replaceFirst('folio-', ''),
        );
      default:
    }
  }

  /// A device heard on the network. One heard for the first time, or back
  /// after it was gone or at another address, is brought up to date: the
  /// ledger, the tasks and the talks, with the files that wait for it. A
  /// phone leaves the network whenever it sleeps; what was said meanwhile
  /// reaches it when it comes back, not only once it answers.
  void _found(OfficePeer heard) {
    if (heard.deviceId == _self?.deviceId) return;
    final before = _peers[heard.deviceId];
    final peer = heard.keepingPlaceOf(before);
    if (kDebugMode && peer.host != null && before?.host == null) {
      debugPrint(
        'Büro ağı: ${peer.name} · ${peer.device} '
        '(${peer.host}:${peer.port}) bulundu',
      );
    }
    _peers[peer.deviceId] = peer;
    notifyListeners();
    if (before == null ||
        !before.online ||
        before.host != peer.host ||
        before.port != peer.port) {
      _ledgerSynced.remove(peer.deviceId);
    }
    if (peer.host != null &&
        isTrusted(peer.deviceId) &&
        _ledgerSynced.add(peer.deviceId)) {
      unawaited(
        _syncLedger(peer)
            .then((_) => _syncTasks(peer))
            .then((_) => _syncChats(peer))
            .then((_) => _syncOfficeParts(peer)),
      );
    }
    if (peer.host != null && peer.userId == _identity?.userId) {
      unawaited(_rememberPlace(peer.deviceId, peer.host!, peer.port));
      unawaited(_syncOwnWith(peer));
    }
  }

  /// A device gone from the network: brought up to date again when back.
  void _lost(String id) {
    final peer = _peers[id];
    if (peer == null) return;
    _peers[id] = peer.gone(DateTime.now());
    _ledgerSynced.remove(id);
    notifyListeners();
  }

  Future<void> _close() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _byAddress.clear();
    await _events?.cancel();
    _events = null;
    try {
      await _discovery?.stop();
    } catch (_) {}
    try {
      await _broadcast?.stop();
    } catch (_) {}
    _discovery = null;
    _broadcast = null;
    await _server?.close();
    _server = null;
  }

  /// For tests: listening as [join] does, without the announcement.
  @visibleForTesting
  Future<void> listenForTesting(
    OfficeIdentity identity,
    OfficePeer self,
  ) async {
    _identity = identity;
    await _loadKnown();
    await ledger.load();
    await tasks.load();
    await chats.load();
    await packages.load();
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_opened);
    _self = OfficePeer(
      deviceId: identity.deviceId,
      userId: identity.userId,
      name: self.name,
      device: self.device,
      platform: self.platform,
      host: '127.0.0.1',
      port: _server!.port,
    );
    OfficeChannel.me = _about(_self!);
    _joined = true;
    // A test of the office: seen by it.
    _officeOpen = true;
  }

  static Map<String, String> _about(OfficePeer self) => {
    'n': self.name,
    'c': self.device,
    'p': self.platform.name,
  };

  /// For tests: a peer as if it had been found.
  /// For tests: [peer] heard on the network, as discovery hears it.
  @visibleForTesting
  void foundForTesting(OfficePeer peer) => _found(peer);

  /// For tests: the device [id] gone from the network.
  @visibleForTesting
  void lostForTesting(String id) => _lost(id);

  @visibleForTesting
  void seenForTesting(OfficePeer peer, {OfficePeer? self, bool office = true}) {
    if (self != null) _self = self;
    _joined = true;
    _officeOpen = office;
    _peers[peer.deviceId] = peer;
    notifyListeners();
  }
}

/// A Folio inviting this one to the document it shares live, as it says
/// of itself: nothing is taken on its word, joining pairs with it first,
/// by a code both screens show.
class GuestInvite {
  const GuestInvite({
    required this.from,
    required this.name,
    required this.title,
  });

  /// The inviting Folio, reached where it said.
  final OfficePeer from;

  /// The lawyer inviting, and the document's title, as it says.
  final String name, title;
}

/// One whom a document can be sent to (see [OfficeNetwork.sendTargets]).
class SendTarget {
  const SendTarget({
    required this.deviceId,
    required this.name,
    required this.detail,
    required this.member,
    required this.online,
    this.remote = false,
  });
  final String deviceId, name, detail;

  /// A member of the office, whose files wait for them; else an own device.
  final bool member;
  final bool online;

  /// An own device reached over the relay when it is not on the network
  /// (a document or a few, 10 MB at most).
  final bool remote;

  /// Whether it can be sent to now.
  bool get reachable => member || online || remote;
}

/// One thing a person's own devices keep alike: what this device has of
/// it, and taking what another has.
class OfficePart {
  const OfficePart({required this.export, required this.merge});

  /// What goes to the member whose device is given.
  final Future<Object?> Function(String toDevice) export;

  /// What came from the member whose device is given; true when anything
  /// here changed.
  final Future<bool> Function(Object? theirs, String fromDevice) merge;
}

class OwnPart {
  const OwnPart({required this.export, required this.merge});
  final Future<Object?> Function() export;

  /// True when anything here changed.
  final Future<bool> Function(Object? theirs) merge;
}

/// The next message of a channel, listened for from when it was made: a
/// broadcast stream keeps none for who was not listening. Waited for
/// [within] a time counted from when it is asked, given up after.
class _Next {
  _Next(Stream<Map<String, Object?>> messages) {
    _sub = messages.listen(
      (m) {
        if (!_got.isCompleted) _got.complete(m);
        cancel();
      },
      onDone: () {
        // Shut with nothing said: known now, not after the whole wait.
        if (!_got.isCompleted) _got.complete(null);
      },
    );
  }

  /// One that never comes.
  _Next.none() {
    _sub = null;
  }

  final _got = Completer<Map<String, Object?>?>();
  StreamSubscription<Map<String, Object?>>? _sub;

  void cancel() => unawaited(_sub?.cancel());

  /// The message, or null when none came in [time]; at once for one that
  /// never comes.
  Future<Map<String, Object?>?> within(Duration time) => _sub == null
      ? Future.value(null)
      : _got.future.timeout(time).catchError((Object _) {
          cancel();
          return null;
        });
}
