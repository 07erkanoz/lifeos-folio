import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_quill/flutter_quill.dart' show ChangeSource, Document;
import 'package:flutter_quill/quill_delta.dart';

import '../../models/document_model.dart';
import '../editor/doc_model_json.dart';
import '../office/office_channel.dart';
import '../office/office_network.dart';
import '../office/office_known.dart';
import '../office/office_pairing.dart';
import '../office/office_peer.dart';
import 'live_remote.dart';

/// A document shared live (the editor's live sharing): the device it is
/// open on streams it to the devices it chose, which see it change as it
/// is written, read-only. The document stays where it is open; the others
/// are shown it, and nothing of it stays with them when it ends.
///
/// The words on the channel (`tip`), each in order on its channel:
/// - from the sharer: `tam` the whole of it at a revision (the body's
///   delta and the blocks its embeds point at), `d` a change of the body
///   taking it to the next revision, `t` a table changed, `s` the writer's
///   selection, `nabiz` still there, `son` the end; `hak` what the viewer
///   may do now, `kalem` who holds the pen (`sende` the viewer itself),
///   `onay` its written change went in at a revision, `red` it did not
///   (the whole follows);
/// - from a viewer: `hazir` ready, `tamiste` the whole again (a change it
///   could not apply), `nabiz`, `ayrildi` gone; with the right to write in
///   turn, `kalemiste` asking for the pen, `kalembirak` giving it back,
///   and holding it `yaz` a change made on the revision `taban`, `s` its
///   selection.
///
/// Written in turn: one holds the pen at a time, the sharer when no one
/// else does. The document stays the sharer's: a change written elsewhere
/// is checked and put in there, then goes to the others as the sharer's
/// own would. The sharer touching it takes the pen back.
/// A word too long for one line goes in `parca`s, its bytes in base64.
///
/// Beside the document, a talk (`mesaj`: its words, and what of the
/// document it quotes): a viewer's goes to the sharer, who passes it on to
/// the others under its writer's name. Kept only while the sharing lasts.
const liveKind = 'canli';

/// What a viewer may do: see it, or also write in it in turn.
enum LiveRight { view, edit }

/// Where one shown it is: invited and not yet answered ([joining]),
/// watching, gone; or not reached, said no, or said nothing in time.
enum LivePeerState {
  joining,
  watching,
  gone,
  unreachable,
  declined,
  unanswered,
}

/// One the document is shared with, and how far it has come.
class LivePeer {
  const LivePeer({
    required this.deviceId,
    required this.name,
    this.right = LiveRight.view,
    this.state = LivePeerState.joining,
    this.code,
  });

  final String deviceId, name;
  final LiveRight right;
  final LivePeerState state;

  /// A guest's: the code its pairing shows on both screens.
  final String? code;

  LivePeer copyWith({LivePeerState? state, LiveRight? right, String? code}) =>
      LivePeer(
        deviceId: deviceId,
        name: name,
        right: right ?? this.right,
        state: state ?? this.state,
        code: code ?? this.code,
      );
}

/// One line of the talk beside a shared document, or a note of who came
/// and went; held here only while the sharing lasts.
class LiveMessage {
  const LiveMessage({
    required this.from,
    required this.text,
    required this.at,
    this.quote,
    this.mine = false,
    this.note = false,
  });

  final String from, text;
  final String? quote;
  final DateTime at;

  /// Written here; a note is said by no one.
  final bool mine, note;
}

/// The most a line of the talk may be, and what it quotes; the most lines
/// held.
const _maxSaid = 2000, _maxQuote = 300, _keptSaid = 300;

/// [v], said by another, as it may be shown: trimmed, cut to [max]; null
/// when nothing is said.
String? _said(Object? v, int max) {
  if (v is! String) return null;
  final s = v.replaceAll(RegExp(r'[\x00-\x08\x0b-\x1f\x7f]'), '').trim();
  if (s.isEmpty) return null;
  return s.length > max ? s.substring(0, max) : s;
}

List<LiveMessage> _then(List<LiveMessage> talk, LiveMessage m) => [
  ...talk.length >= _keptSaid ? talk.skip(talk.length - _keptSaid + 1) : talk,
  m,
];

/// A word's bytes at most in one line: sealed, written in base64 twice and
/// wrapped, it stays well within the channel's megabyte a line.
const _piece = 256 * 1024;

/// The most a word may be put together from: a document with its pictures.
const _maxWord = 64 * 1024 * 1024;

/// A word larger than a viewer would put together.
class _TooLarge implements Exception {
  const _TooLarge();
}

/// The words of one word, itself or its pieces, and their bytes.
({List<Map<String, Object?>> words, int bytes}) _words(
  Map<String, Object?> word,
  int id,
) {
  final bytes = utf8.encode(jsonEncode(word));
  if (bytes.length > _maxWord) throw const _TooLarge();
  if (bytes.length <= _piece) return (words: [word], bytes: bytes.length);
  final n = (bytes.length / _piece).ceil();
  final words = [
    for (var i = 0; i < n; i++)
      {
        'tip': 'parca',
        'id': id,
        'i': i,
        'n': n,
        'veri': base64Encode(
          bytes.sublist(
            i * _piece,
            (i + 1) * _piece > bytes.length ? bytes.length : (i + 1) * _piece,
          ),
        ),
      },
  ];
  return (words: words, bytes: (bytes.length * 4 / 3).ceil() + n * 64);
}

/// Words put together again from their pieces; a broken word is said so.
class _Assembler {
  Object? _id;
  int _n = 0, _bytes = 0;
  final _parts = <int, List<int>>{};

  /// When the word being put together began; null while none is.
  DateTime? begun;

  void clear() {
    begun = null;
    _id = null;
    _n = 0;
    _bytes = 0;
    _parts.clear();
  }

  /// The word [m] is or completes; null while pieces are to come. Throws
  /// [FormatException] for pieces that cannot make a word.
  Map<String, Object?>? take(Map<String, Object?> m) {
    if (m['tip'] != 'parca') return m;
    final id = m['id'], i = m['i'], n = m['n'], data = m['veri'];
    if (i is! int || n is! int || data is! String || n < 1) {
      throw const FormatException('parça');
    }
    if (id != _id) {
      // A word begun anew: the one before was not finished, and is gone.
      clear();
      _id = id;
      _n = n;
      begun = DateTime.now();
    }
    if (n != _n || i < 0 || i >= n || _parts.containsKey(i)) {
      clear();
      throw const FormatException('parça sırası');
    }
    final bytes = base64Decode(data);
    _bytes += bytes.length;
    if (_bytes > _maxWord || n * _piece > _maxWord + _piece) {
      clear();
      throw const FormatException('parça boyu');
    }
    _parts[i] = bytes;
    if (_parts.length < n) return null;
    final all = <int>[for (var k = 0; k < n; k++) ..._parts[k]!];
    clear();
    final word = jsonDecode(utf8.decode(all));
    if (word is! Map) throw const FormatException('söz');
    return word.cast<String, Object?>();
  }
}

/// The document as it stands, to be shown whole: its body as the editor
/// holds it, and the blocks its embeds point at.
typedef LiveSnapshot = ({List<Object?> delta, List<DocBlock> blocks});

/// One viewer of the sharer's: its channel, and what is still to go on it,
/// sent one word (all its pieces) after another.
class _Viewer {
  _Viewer(this.channel, [this.grant]);

  final OfficeChannel channel;

  /// The guest's grant it was shown under, if a guest.
  final KnownDevice? grant;
  Future<void> queue = Future.value();
  bool ready = false;

  /// Heard from at all: one that closed without a word turned the channel
  /// away, it did not leave.
  bool spoke = false;

  /// Bytes waiting to go: a viewer too far behind is given the whole
  /// again, once it has caught up, rather than every change.
  int waiting = 0;
  bool behind = false;

  /// The whole is to go, taken once the editor has told every change it
  /// made: the changes until then are in it, and do not go on their own.
  bool wholePending = false;

  /// A whole on its way, and another asked for meanwhile: that one is
  /// taken when this one has gone, one at a time, the changes waiting.
  bool wholeOnWay = false, wholeAgain = false;
  DateTime heard = DateTime.now();
}

/// The side the document is open on.
class LiveShareHost {
  LiveShareHost({
    required this.title,
    required this.snapshot,
    required this.blockCount,
    OfficeNetwork? network,
    this.heartbeat = const Duration(seconds: 10),
    this.apply,
  }) : _net = network ?? OfficeNetwork.instance;

  /// Puts a change written by the one holding the pen in the document
  /// where it is open; false when it may not go in (see [acceptable]).
  /// No one is given the pen without it.
  bool Function(Delta change)? apply;

  /// Who holds the pen: null, the sharer.
  final pen = ValueNotifier<String?>(null);

  /// Who asked for the pen, the first first.
  final asking = ValueNotifier<List<String>>(const []);

  /// How long the pen stays with one who writes nothing.
  Duration penIdle = const Duration(minutes: 2);
  Timer? _idle;

  /// Counted up each time the pen is given: a word of an earlier turn,
  /// still on its way, is not taken for one of this turn.
  int _turn = 0;
  final _rights = <String, LiveRight>{};

  /// The most a change written elsewhere may be, put in one go.
  static const _maxWrite = 2 * 1024 * 1024;

  /// Whether [change], written by another, may go in [doc]: words put
  /// in before the last line's end, kept or taken out, with marks Folio
  /// itself makes (each of its kind and in its bounds, a line's only on
  /// line ends); no picture or table put in, taken out or marked, the
  /// last line's end never taken, every length a count.
  static bool acceptable(Delta change, Document doc) {
    // Nothing written is nothing to put in.
    if (change.isEmpty) return false;
    final base = doc.toDelta();
    final length = doc.length;
    // A line's layout only as some line here already has it.
    final layouts = <String>{
      for (final op in base.operations)
        if (op.attributes?['doc-layout'] case final Object layout)
          jsonEncode(layout),
    };
    var index = 0;
    for (final op in change.operations) {
      final n = op.length;
      if (n == null || n <= 0) return false;
      final attributes = op.attributes;
      // Marks given, none empty; taken off (null) only from what is kept.
      if (attributes != null && attributes.isEmpty) return false;
      if (attributes != null &&
          !op.isRetain &&
          attributes.values.any((v) => v == null)) {
        return false;
      }
      if (!_marksAllowed(attributes, layouts)) return false;
      final lineMarks =
          attributes != null && attributes.keys.any(_lineKeys.contains);
      // A word's marks never on a line's end, as Quill keeps them.
      final wordMarks =
          attributes != null &&
          attributes.keys.any((k) => !_lineKeys.contains(k));
      if (op.isInsert) {
        final data = op.data;
        if (data is! String || data.length != n) return false;
        if (index > length - 1) return false;
        if (lineMarks && data.replaceAll('\n', '').isNotEmpty) return false;
        if (wordMarks && data.contains('\n')) return false;
      } else if (op.isDelete) {
        if (index + n > length - 1) return false;
        if (!_wordsOnly(base.slice(index, index + n))) return false;
        index += n;
      } else if (op.isRetain) {
        if (index + n > length) return false;
        if (attributes != null) {
          final marked = base.slice(index, index + n);
          if (!_wordsOnly(marked)) return false;
          if (lineMarks &&
              marked.operations.any(
                (o) => (o.data as String).replaceAll('\n', '').isNotEmpty,
              )) {
            return false;
          }
          if (wordMarks &&
              marked.operations.any((o) => (o.data as String).contains('\n'))) {
            return false;
          }
        }
        index += n;
      } else {
        return false;
      }
    }
    // Typing (words put in or taken out at one place) goes in as it is;
    // anything more is tried on a copy first, and must come out there as
    // the delta says: not half put in here.
    if (_typing(change)) return true;
    try {
      final expected = base.compose(change);
      final probe = Document.fromDelta(base)
        ..compose(change, ChangeSource.remote);
      // The tree itself, not the delta it keeps beside it: the two may
      // part where Quill's own checks are off.
      return probe.root.toDelta() == expected;
    } catch (_) {
      return false;
    }
  }

  /// A keystroke's change: kept up to one place, then words put in on one
  /// line, or taken out.
  static bool _typing(Delta change) {
    final ops = change.operations;
    var i = 0;
    if (i < ops.length && ops[i].isRetain) {
      if (ops[i].attributes != null) return false;
      i++;
    }
    if (i >= ops.length) return true;
    final op = ops[i];
    if (i != ops.length - 1) return false;
    if (op.isDelete) return true;
    return op.isInsert &&
        op.data is String &&
        !(op.data as String).contains('\n') &&
        (op.attributes?.values.every((v) => v != null) ?? true);
  }

  static bool _wordsOnly(Delta d) =>
      d.operations.every((o) => o.isInsert && o.data is String);

  /// Marks of a line, put on its end.
  static const _lineKeys = {
    'header',
    'align',
    'list',
    'indent',
    'direction',
    'blockquote',
    'line-height',
    'doc-layout',
  };

  /// The marks Folio makes, the only ones taken from another.
  static const _markKeys = {
    'bold',
    'italic',
    'underline',
    'strike',
    'blockquote',
    'script',
    'font',
    'size',
    'color',
    'background',
    'link',
    'header',
    'align',
    'list',
    'indent',
    'direction',
    'line-height',
    'doc-layout',
  };

  /// A colour as Quill reads it: six or eight hex digits after a hash.
  static final _hex = RegExp(r'^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$');
  static final _scheme = RegExp(r'^(https?:|mailto:|tel:)');
  static final _control = RegExp(r'[\x00-\x1F<>]');

  /// Whether each mark is one Folio makes, of its kind and in its bounds;
  /// any of them may be taken off.
  static bool _marksAllowed(
    Map<String, dynamic>? attributes,
    Set<String> layouts,
  ) {
    if (attributes == null) return true;
    if (attributes.length > 16) return false;
    for (final MapEntry(:key, :value) in attributes.entries) {
      if (!_markKeys.contains(key)) return false;
      final ok =
          value == null ||
          switch (key) {
            'bold' ||
            'italic' ||
            'underline' ||
            'strike' ||
            'blockquote' => value == true,
            'script' => value == 'sub' || value == 'super',
            'font' =>
              value is String &&
                  value.isNotEmpty &&
                  value.length <= 64 &&
                  !_control.hasMatch(value),
            'size' => _sizeOk(value),
            'color' || 'background' => value is String && _hex.hasMatch(value),
            'link' =>
              value is String &&
                  value.length <= 2048 &&
                  _scheme.hasMatch(value),
            'header' => value is int && value >= 1 && value <= 6,
            'align' => const [
              'left',
              'center',
              'right',
              'justify',
            ].contains(value),
            'list' => const [
              'ordered',
              'bullet',
              'checked',
              'unchecked',
            ].contains(value),
            'indent' => value is int && value >= 1 && value <= 8,
            'direction' => value == 'rtl',
            'line-height' => value is num && value >= 0.5 && value <= 5,
            'doc-layout' => value is Map && layouts.contains(jsonEncode(value)),
            _ => false,
          };
      if (!ok) return false;
    }
    return true;
  }

  static bool _sizeOk(Object value) {
    final n = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value)
        : null;
    if (n != null) return n >= 1 && n <= 400;
    return const ['small', 'large', 'huge'].contains(value);
  }

  /// [deviceId] by the name it is shown it under.
  String nameOf(String deviceId) => _nameOf(deviceId);

  String _nameOf(String deviceId) =>
      peers.value.where((p) => p.deviceId == deviceId).firstOrNull?.name ??
      'Biri';

  /// The name of who holds the pen; null while the sharer does.
  String? get penName => pen.value == null ? null : _nameOf(pen.value!);

  /// What [deviceId] may do: see it, or write in it in turn.
  LiveRight rightOf(String deviceId) => _rights[deviceId] ?? LiveRight.view;

  /// [deviceId] may now do [right]; told at once if it watches. One that
  /// may only see it no more holds the pen or asks for it.
  void setRight(String deviceId, LiveRight right) {
    if (_closed) return;
    _rights[deviceId] = right;
    peers.value = [
      for (final p in peers.value)
        if (p.deviceId == deviceId) p.copyWith(right: right) else p,
    ];
    if (right == LiveRight.view) {
      _unask(deviceId);
      if (pen.value == deviceId) takeBack();
    }
    final v = _viewers[deviceId];
    if (v != null && v.ready) _enqueue(v, {'tip': 'hak', 'hak': right.name});
  }

  void _unask(String deviceId) {
    if (!asking.value.contains(deviceId)) return;
    asking.value = [
      for (final a in asking.value)
        if (a != deviceId) a,
    ];
  }

  /// The pen to [deviceId], if it may write and watches: the sharer's
  /// document is only read here meanwhile.
  bool give(String deviceId) {
    final v = _viewers[deviceId];
    if (_closed || apply == null || v == null || !v.ready) return false;
    if (rightOf(deviceId) != LiveRight.edit) return false;
    _unask(deviceId);
    _turn++;
    pen.value = deviceId;
    _penTold();
    _stillWriting();
    return true;
  }

  /// [deviceId]'s asking for the pen turned down; told so, that it may
  /// ask again.
  void turnDown(String deviceId) {
    _unask(deviceId);
    final v = _viewers[deviceId];
    if (v != null && v.ready) _enqueue(v, const {'tip': 'istekred'});
  }

  /// The pen back with the sharer; a change still on its way from the one
  /// who held it is not put in.
  void takeBack() {
    if (pen.value == null) return;
    _idle?.cancel();
    _idle = null;
    _turn++;
    pen.value = null;
    if (!_closed) _penTold();
  }

  void _stillWriting() {
    _idle?.cancel();
    _idle = Timer(penIdle, takeBack);
  }

  Map<String, Object?> _penWord(String? deviceId) => {
    'tip': 'kalem',
    'tur': _turn,
    'sende': deviceId != null && pen.value == deviceId,
    'kimde': penName ?? '',
  };

  void _penTold() {
    for (final e in _viewers.entries) {
      if (e.value.ready) _enqueue(e.value, _penWord(e.key));
    }
  }

  /// A change [deviceId] wrote: put in if it holds the pen and wrote it on
  /// the document as it stands here; else turned down, the whole sent.
  void _written(String deviceId, _Viewer v, Map<String, Object?> m) {
    final base = m['taban'], d = m['delta'];
    void refuse() {
      _enqueue(v, const {'tip': 'red'});
      _sendWhole(v);
    }

    if (_closed ||
        pen.value != deviceId ||
        m['tur'] != _turn ||
        rightOf(deviceId) != LiveRight.edit ||
        base is! int ||
        d is! List ||
        base != _rev) {
      return refuse();
    }
    final Delta change;
    try {
      if (utf8.encode(jsonEncode(d)).length > _maxWrite) return refuse();
      change = Delta.fromJson(d);
    } catch (_) {
      return refuse();
    }
    final put = apply;
    var went = false;
    try {
      went = put != null && put(change);
    } catch (_) {
      went = false;
    }
    if (!went) return refuse();
    _stillWriting();
    _rev++;
    for (final e in _viewers.entries) {
      final o = e.value;
      if (!o.ready) continue;
      _enqueue(
        o,
        identical(o, v)
            ? {'tip': 'onay', 'rev': _rev}
            : {'tip': 'd', 'rev': _rev, 'delta': d},
        change: true,
      );
    }
  }

  /// Where the one holding the pen is, to the others.
  void _theirSelection(String deviceId, Map<String, Object?> m) {
    final s = m['s'];
    if (pen.value != deviceId || m['tur'] != _turn) return;
    if (s is! List || s.length != 2 || s[0] is! int || s[1] is! int) return;
    _selection = (base: s[0] as int, extent: s[1] as int);
    final word = {'tip': 's', 's': s};
    for (final e in _viewers.entries) {
      if (e.key != deviceId && e.value.ready) {
        _enqueue(e.value, word, change: true);
      }
    }
  }

  final String title;
  final LiveSnapshot Function() snapshot;

  /// How many blocks the body's embeds point at now: one more, a table
  /// put in, and the whole goes, the table with it.
  final int Function() blockCount;
  final OfficeNetwork _net;
  final Duration heartbeat;

  /// Who it is shared with, as they come and go.
  final peers = ValueNotifier<List<LivePeer>>(const []);

  /// The talk beside it, the sharer's and the others'.
  final chat = ValueNotifier<List<LiveMessage>>(const []);

  /// The sharer's name, as the others see it in the talk.
  String me = '';

  /// [text] said to everyone watching, quoting [quote] of the document.
  void say(String text, {String? quote}) {
    final t = _said(text, _maxSaid);
    if (t == null || _closed) return;
    final q = _said(quote, _maxQuote);
    chat.value = _then(
      chat.value,
      LiveMessage(
        from: 'Siz',
        text: t,
        quote: q,
        at: DateTime.now(),
        mine: true,
      ),
    );
    final word = {'tip': 'mesaj', 'kim': me, 'metin': t, 'alinti': ?q};
    for (final v in _ready) {
      _enqueue(v, word);
    }
  }

  /// [deviceId]'s line, put in the talk and passed on to the others.
  void _heard(String deviceId, Map<String, Object?> m) {
    final t = _said(m['metin'], _maxSaid);
    if (t == null) return;
    final q = _said(m['alinti'], _maxQuote);
    final name = _nameOf(deviceId);
    chat.value = _then(
      chat.value,
      LiveMessage(from: name, text: t, quote: q, at: DateTime.now()),
    );
    final word = {'tip': 'mesaj', 'kim': name, 'metin': t, 'alinti': ?q};
    for (final e in _viewers.entries) {
      if (e.key != deviceId && e.value.ready) _enqueue(e.value, word);
    }
  }

  void _note(String text) {
    chat.value = _then(
      chat.value,
      LiveMessage(from: '', text: text, at: DateTime.now(), note: true),
    );
  }

  final _viewers = <String, _Viewer>{};

  /// Each device's invitation, counted: one withdrawn or made again while
  /// it was being made is not let through when its channel comes.
  final _invitations = <String, int>{};
  int _rev = 0, _blocksSent = -1, _wordId = 0;
  Timer? _selectionTimer, _tableTimer, _pulse;
  ({int base, int extent})? _selection;
  final _tables = <int, DocBlock>{};
  bool _closed = false;

  bool get closed => _closed;

  /// Guests shown it, by the grant each came with: that grant forgotten
  /// by the network when they go, not one made since.
  final _guestIds = <String, KnownDevice>{};

  /// Every guest it was shown to, gone or not: listed as a guest still.
  final _wereGuests = <String>{};

  /// Whether [deviceId] is, or was, a guest shown it.
  bool isGuest(String deviceId) => _wereGuests.contains(deviceId);

  /// Whether guests it invited may join it now: only one document takes
  /// them at a time, the last to invite one.
  bool get takingGuests => !_closed && identical(_net.guestOwner, this);

  /// How long one invited has to answer.
  static const answerWithin = Duration(minutes: 2);

  /// Guests taken (or no longer): one invited that joins, its code seen
  /// on both screens, is shown the document at once.
  Future<void> takeGuests(bool take) async {
    if (take && !_closed) {
      await _net.openToGuests(
        this,
        title: title,
        onPairing: _guestPairing,
        onGuest: (grant, name, office) {
          // One of the person's own devices, or the office's, that joined
          // by the code: shown it the way it is known, not as a guest. As a
          // guest the network would not open it the channel at all (it is
          // no guest), and the code matched on both screens while nothing
          // came (21 Ekim 2026).
          final known = _net.knownByGrant(grant);
          if (known != null) {
            final member = _net.ledger.member(grant.deviceId);
            final own = _net.ownKnown.any((d) => d.deviceId == grant.deviceId);
            final named = own
                ? (known.device.trim().isNotEmpty ? known.device : known.name)
                : (member?.name ?? known.name);
            unawaited(() async {
              await invite(
                grant.deviceId,
                named.trim().isEmpty ? 'Cihazınız' : named,
                office: !own && member != null,
              );
              await _net.forgetGuest(grant.deviceId, grant);
            }());
            return;
          }
          final named = [
            if (name.isNotEmpty) name else 'Misafir',
            if (office.isNotEmpty) '($office)',
          ].join(' ');
          unawaited(invite(grant.deviceId, named, guest: grant));
        },
      );
    } else {
      await _net.closeToGuests(this);
    }
  }

  /// [guest], a Folio of no office's nor the person's, invited: its user
  /// asked, and shown it once they join, both screens showing the same
  /// code. False when it could not be told.
  Future<bool> inviteGuest(OfficePeer guest) async {
    if (_closed || _viewers.containsKey(guest.deviceId)) return false;
    if (!takingGuests) await takeGuests(true);
    final id = guest.deviceId;
    final mine = (_invitations[id] ?? 0) + 1;
    _invitations[id] = mine;
    _wereGuests.add(id);
    final name = guest.name.trim().isNotEmpty ? guest.name : guest.device;
    peers.value = [
      for (final p in peers.value)
        if (p.deviceId != id) p,
      LivePeer(
        deviceId: id,
        name: name.trim().isEmpty ? 'Misafir' : name,
        right: rightOf(id),
      ),
    ];
    final told = await _net.inviteGuest(this, guest);
    if (_closed || _invitations[id] != mine) return false;
    if (!told) {
      _net.uninviteGuest(this, id);
      _set(id, LivePeerState.unreachable);
      return false;
    }
    // Not answered in time: invited no more.
    Timer(answerWithin + const Duration(seconds: 30), () {
      if (_closed || _invitations[id] != mine || _viewers.containsKey(id)) {
        return;
      }
      if (peers.value.any(
        (p) => p.deviceId == id && p.state == LivePeerState.joining,
      )) {
        _net.uninviteGuest(this, id);
        _set(id, LivePeerState.unanswered);
      }
    });
    return true;
  }

  /// An invited guest's pairing as it goes: its code shown on its row,
  /// and its saying no, or nothing, there too.
  void _guestPairing(String deviceId, OfficePairing pairing) {
    final mine = _invitations[deviceId];
    void step() {
      if (_closed || _invitations[deviceId] != mine) {
        pairing.removeListener(step);
        return;
      }
      final code = pairing.code;
      if (code != null) {
        peers.value = [
          for (final p in peers.value)
            if (p.deviceId == deviceId && p.code != code)
              p.copyWith(code: code)
            else
              p,
        ];
      }
      if (!pairing.finished) return;
      pairing.removeListener(step);
      if (pairing.state == PairingState.done) return;
      _set(
        deviceId,
        pairing.state == PairingState.rejected
            ? LivePeerState.declined
            : pairing.reason == 'Süre doldu.'
            ? LivePeerState.unanswered
            : LivePeerState.unreachable,
      );
    }

    pairing.addListener(step);
    step();
  }

  bool get sharing =>
      !_closed &&
      peers.value.any(
        (p) =>
            p.state == LivePeerState.joining ||
            p.state == LivePeerState.watching,
      );

  void _set(String deviceId, LivePeerState state) {
    final before = peers.value.where((p) => p.deviceId == deviceId).firstOrNull;
    if (before != null && before.state != state) {
      if (state == LivePeerState.watching) _note('${before.name} katıldı');
      if (state == LivePeerState.gone &&
          before.state == LivePeerState.watching) {
        _note('${before.name} ayrıldı');
      }
    }
    peers.value = [
      for (final p in peers.value)
        if (p.deviceId == deviceId) p.copyWith(state: state) else p,
    ];
  }

  /// [deviceId] shown the document: one of the person's own, or with
  /// [office] a member of the office's, or with [known] a device known by
  /// a code alone (KVKK: only the one chosen).
  Future<bool> invite(
    String deviceId,
    String name, {
    bool office = false,
    bool known = false,
    KnownDevice? guest,
  }) async {
    if (_closed || _viewers.containsKey(deviceId)) {
      // Not shown it: the guest's grant not kept for nothing.
      if (guest != null) await _net.forgetGuest(deviceId, guest);
      return false;
    }
    final mine = (_invitations[deviceId] ?? 0) + 1;
    _invitations[deviceId] = mine;
    if (guest != null) {
      final before = _guestIds[deviceId];
      if (before != null && !identical(before, guest)) {
        await _net.forgetGuest(deviceId, before);
      }
      _guestIds[deviceId] = guest;
      _wereGuests.add(deviceId);
    }
    final code = peers.value
        .where((p) => p.deviceId == deviceId)
        .firstOrNull
        ?.code;
    peers.value = [
      for (final p in peers.value)
        if (p.deviceId != deviceId) p,
      LivePeer(
        deviceId: deviceId,
        name: name,
        right: rightOf(deviceId),
        code: guest != null ? code : null,
      ),
    ];
    if (office) {
      _members.add(deviceId);
    } else {
      _members.remove(deviceId);
    }
    var tried = await _net.openStream(
      deviceId,
      liveKind,
      body: {'baslik': title, 'izin': rightOf(deviceId).name},
      office: office,
      known: known,
      guest: guest != null,
    );
    // A guest may not yet have taken this Folio in when it is reached
    // (its pairing's last word and this channel go apart): tried again a
    // few times.
    for (final wait in const [200, 600, 1500]) {
      if (tried != null || guest == null || _closed) break;
      if (_invitations[deviceId] != mine) break;
      await Future<void>.delayed(Duration(milliseconds: wait));
      tried = await _net.openStream(
        deviceId,
        liveKind,
        body: {'baslik': title, 'izin': rightOf(deviceId).name},
        guest: true,
      );
    }
    final ch = tried;
    if (_closed || _invitations[deviceId] != mine) {
      // Withdrawn, or made again, while it was being made.
      if (ch != null) unawaited(_shut(ch));
      if (guest != null) await _forgetGuest(deviceId, guest);
      return false;
    }
    if (ch == null) {
      _set(deviceId, LivePeerState.unreachable);
      if (guest != null) await _forgetGuest(deviceId, guest);
      return false;
    }
    _watch(deviceId, ch, guest);
    return true;
  }

  /// [ch], [deviceId]'s channel, listened to: it watches once it says it
  /// is ready, and is dropped if it does not in time.
  void _watch(String deviceId, OfficeChannel ch, [KnownDevice? guest]) {
    final v = _Viewer(ch, guest);
    _viewers[deviceId] = v;
    _pulse ??= Timer.periodic(heartbeat, (_) => _beat());
    final assembler = _Assembler();
    ch.messages.listen(
      (raw) {
        v.heard = DateTime.now();
        v.spoke = true;
        try {
          final m = assembler.take(raw);
          switch (m?['tip']) {
            case 'hazir':
              v.ready = true;
              _set(deviceId, LivePeerState.watching);
              _sendWhole(v);
            case 'tamiste':
              _sendWhole(v);
            case 'ayrildi':
              unawaited(_drop(deviceId, ch));
            case 'reddetti':
              unawaited(_drop(deviceId, ch, LivePeerState.declined));
            case 'kalemiste':
              if (rightOf(deviceId) == LiveRight.edit &&
                  apply != null &&
                  pen.value != deviceId &&
                  !asking.value.contains(deviceId)) {
                asking.value = [...asking.value, deviceId];
              }
            case 'kalembirak':
              if (pen.value == deviceId && m!['tur'] == _turn) takeBack();
            case 'yaz':
              if (identical(_viewers[deviceId], v)) _written(deviceId, v, m!);
            case 's':
              _theirSelection(deviceId, m!);
            case 'mesaj':
              if (v.ready) _heard(deviceId, m!);
          }
        } catch (_) {
          unawaited(_drop(deviceId, ch));
        }
      },
      onDone: () => _drop(deviceId, ch),
      onError: (Object _) => _drop(deviceId, ch),
    );
    // Not joined in a while: asked on the other side, and not answered.
    Timer(answerWithin, () {
      if (identical(_viewers[deviceId], v) && !v.ready) {
        unawaited(_drop(deviceId, ch, LivePeerState.unanswered));
      }
    });
  }

  /// Those shown it as members of the office: no more once they are not.
  final _members = <String>{};

  /// Those shown it from another office, over the relay (live_remote.dart).
  final _remote = <String>{};

  /// The invitation by a code waiting now, if one is: one at a time.
  final remoteInvite = ValueNotifier<RemoteInvite?>(null);

  /// A new invitation by a code, the one waiting before withdrawn.
  RemoteInvite inviteRemote() {
    final before = remoteInvite.value;
    if (before != null && before.open) unawaited(before.decline());
    return remoteInvite.value = RemoteInvite.make();
  }

  /// Whether [deviceId] came from another office, by an invitation's code.
  bool isRemote(String deviceId) => _remote.contains(deviceId);

  /// [name], who came from another office with an invitation's code and
  /// was let in, shown it over [ch] with [right]; the sharer named [from]
  /// to them. False when the sharing ended meanwhile.
  Future<bool> showRemote(
    String deviceId,
    String name,
    OfficeChannel ch,
    LiveRight right, {
    String from = '',
  }) async {
    if (_closed || _viewers.containsKey(deviceId)) {
      unawaited(_shut(ch));
      return false;
    }
    _remote.add(deviceId);
    _rights[deviceId] = right;
    peers.value = [
      for (final p in peers.value)
        if (p.deviceId != deviceId) p,
      LivePeer(deviceId: deviceId, name: name, right: right),
    ];
    _watch(deviceId, ch);
    try {
      await ch.send({
        'tip': 'davet',
        'baslik': title,
        'izin': right.name,
        'ad': from,
      });
    } catch (_) {
      unawaited(_drop(deviceId, ch));
      return false;
    }
    return true;
  }

  /// [ch] of [deviceId] dropped: only that channel, not one made since.
  Future<void> _drop(
    String deviceId,
    OfficeChannel ch, [
    LivePeerState state = LivePeerState.gone,
  ]) async {
    final v = _viewers[deviceId];
    if (v == null || !identical(v.channel, ch)) return;
    _viewers.remove(deviceId);
    _set(
      deviceId,
      state == LivePeerState.gone && !v.spoke
          ? LivePeerState.unreachable
          : state,
    );
    _unask(deviceId);
    if (pen.value == deviceId) takeBack();
    await _shut(ch);
    if (v.grant != null) await _forgetGuest(deviceId, v.grant);
  }

  static Future<void> _shut(OfficeChannel ch) async {
    if (ch.closed) return;
    try {
      await ch.close().timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {}
  }

  String? _idOf(_Viewer v) => _viewers.entries
      .where((e) => identical(e.value, v))
      .map((e) => e.key)
      .firstOrNull;

  /// [word] put after what is still to go to [v], all its pieces at once,
  /// and waited on until it has gone out: a slow viewer holds the next
  /// word back, not memory.
  void _enqueue(_Viewer v, Map<String, Object?> word, {bool change = false}) {
    if (_closed || v.channel.closed) return;
    if (change && (v.behind || v.wholePending || v.wholeAgain)) return;
    final ({List<Map<String, Object?>> words, int bytes}) out;
    try {
      out = _words(word, ++_wordId);
    } catch (_) {
      // Larger than a viewer takes: not shown at all.
      final id = _idOf(v);
      if (id != null) {
        unawaited(_drop(id, v.channel, LivePeerState.unreachable));
      }
      return;
    }
    v.waiting += out.bytes;
    if (change && v.waiting > 8 * 1024 * 1024) {
      // Too far behind: the changes stop, and the whole goes once what is
      // on its way has gone.
      v.behind = true;
    }
    v.queue = v.queue.then((_) async {
      try {
        for (final w in out.words) {
          if (_closed || v.channel.closed) return;
          await v.channel.send(w);
        }
        await v.channel.drain().timeout(const Duration(seconds: 30));
      } catch (_) {
        final id = _idOf(v);
        if (id != null) unawaited(_drop(id, v.channel));
      } finally {
        v.waiting -= out.bytes;
        if (v.behind && v.waiting <= 0) {
          v.behind = false;
          _sendWhole(v);
        }
      }
    });
  }

  /// The whole of it to [v], taken in a moment: once the editor has told
  /// every change it made, so that the whole is the document at the
  /// revision it says and the changes after it are the ones put after it.
  /// Asked again before it is taken: the one taking does.
  void _sendWhole(_Viewer v) {
    if (v.wholePending || _closed) return;
    if (v.wholeOnWay) {
      v.wholeAgain = true;
      return;
    }
    v.wholePending = true;
    Timer.run(() {
      v.wholePending = false;
      if (_closed || v.channel.closed || _idOf(v) == null) return;
      try {
        final s = snapshot();
        _blocksSent = s.blocks.length;
        v.wholeOnWay = true;
        _enqueue(v, {
          'tip': 'tam',
          'rev': _rev,
          'baslik': title,
          'delta': s.delta,
          'bloklar': DocModelJson.encode(DocModel(blocks: s.blocks)),
          if (_selection case final sel?) 's': [sel.base, sel.extent],
          'hak': rightOf(_idOf(v) ?? '').name,
          'kalem': _penWord(_idOf(v)),
        });
        v.queue = v.queue.then((_) {
          v.wholeOnWay = false;
          if (v.wholeAgain) {
            v.wholeAgain = false;
            _sendWhole(v);
          }
        });
      } catch (_) {
        final id = _idOf(v);
        if (id != null) unawaited(_drop(id, v.channel));
      }
    });
  }

  Iterable<_Viewer> get _ready => _viewers.values.where((v) => v.ready);

  /// A change of the body, as the editor made it.
  void body(Delta change) {
    if (_closed || _viewers.isEmpty) return;
    // The sharer wrote: the pen is theirs again.
    takeBack();
    _rev++;
    if (blockCount() != _blocksSent) {
      // A table put in or taken out: its block goes with the whole.
      _wholeForAll();
      return;
    }
    final word = {'tip': 'd', 'rev': _rev, 'delta': change.toJson()};
    // A viewer whose whole is still to be taken has this change in it.
    for (final v in _ready) {
      _enqueue(v, word, change: true);
    }
  }

  /// Table [index] (an embed's block) changed: sent within a moment, the
  /// last of a burst of keystrokes in a cell.
  void table(int index, DocBlock block) {
    if (_closed || _viewers.isEmpty) return;
    // The sharer changed a table: the pen is theirs again.
    takeBack();
    _tables[index] = block;
    _tableTimer ??= Timer(const Duration(milliseconds: 150), () {
      _tableTimer = null;
      final changed = Map.of(_tables);
      _tables.clear();
      for (final e in changed.entries) {
        final word = {
          'tip': 't',
          'i': e.key,
          'blok': DocModelJson.encode(DocModel(blocks: [e.value])),
        };
        for (final v in _ready) {
          _enqueue(v, word, change: true);
        }
      }
    });
  }

  /// Something the body's changes do not carry: the whole again.
  void whole() {
    if (_closed || _viewers.isEmpty) return;
    takeBack();
    _rev++;
    _wholeForAll();
  }

  /// The whole to every viewer; a table's change waiting to go is in it,
  /// and does not go after it over what may be another table by then.
  void _wholeForAll() {
    _tableTimer?.cancel();
    _tableTimer = null;
    _tables.clear();
    for (final v in _ready) {
      _sendWhole(v);
    }
  }

  /// Where the writer is; sent at most a few times a second.
  void selection(int base, int extent) {
    // The one writing's selection is shown meanwhile, not the sharer's.
    if (pen.value != null) return;
    _selection = (base: base, extent: extent);
    if (_closed || _viewers.isEmpty || _selectionTimer != null) return;
    _selectionTimer = Timer(const Duration(milliseconds: 120), () {
      _selectionTimer = null;
      final sel = _selection;
      if (sel == null) return;
      final word = {
        'tip': 's',
        's': [sel.base, sel.extent],
      };
      for (final v in _ready) {
        _enqueue(v, word, change: true);
      }
    });
  }

  /// Still there, both ways: a viewer not heard from in over three beats
  /// is taken as gone.
  void _beat() {
    final now = DateTime.now();
    for (final e in _viewers.entries.toList()) {
      if (now.difference(e.value.heard) > heartbeat * 3.5) {
        unawaited(_drop(e.key, e.value.channel));
        continue;
      }
      // Taken off the office meanwhile, by this manager or another.
      if (_members.contains(e.key) && _net.ledger.member(e.key) == null) {
        unawaited(remove(e.key));
        continue;
      }
      _enqueue(e.value, const {'tip': 'nabiz'});
    }
  }

  /// The guest's grant let go: [only] that one, if given.
  Future<void> _forgetGuest(String deviceId, [KnownDevice? only]) async {
    final grant = _guestIds[deviceId];
    if (grant == null || (only != null && !identical(grant, only))) return;
    _guestIds.remove(deviceId);
    await _net.forgetGuest(deviceId, grant);
  }

  /// [deviceId] shown it no more, or invited no more.
  Future<void> remove(String deviceId) async {
    _invitations[deviceId] = (_invitations[deviceId] ?? 0) + 1;
    _net.uninviteGuest(this, deviceId);
    final v = _viewers.remove(deviceId);
    peers.value = [
      for (final p in peers.value)
        if (p.deviceId != deviceId) p,
    ];
    _unask(deviceId);
    if (pen.value == deviceId) takeBack();
    // The grant it was shown under, taken now: one made while saying
    // goodbye is not this one.
    final grant = _guestIds[deviceId];
    if (v != null) await _farewell(v.channel);
    if (grant != null) await _forgetGuest(deviceId, grant);
  }

  static Future<void> _farewell(OfficeChannel ch) async {
    try {
      await ch
          .send({'tip': 'son'})
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
    await _shut(ch);
  }

  /// The sharing ended for all: nothing more goes from the moment it is
  /// asked; the channels are closed together, none waiting on another.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // No guest taken from here on, before anything is waited for.
    unawaited(_net.closeToGuests(this));
    unawaited(remoteInvite.value?.decline());
    _selectionTimer?.cancel();
    _tableTimer?.cancel();
    _pulse?.cancel();
    _idle?.cancel();
    pen.value = null;
    asking.value = const [];
    for (final id in _invitations.keys.toList()) {
      _invitations[id] = _invitations[id]! + 1;
    }
    final viewers = _viewers.values.toList();
    _viewers.clear();
    peers.value = const [];
    // Nothing of the talk kept either.
    chat.value = const [];
    await Future.wait([for (final v in viewers) _farewell(v.channel)]);
    for (final id in _guestIds.keys.toList()) {
      await _forgetGuest(id);
    }
  }
}

/// The side a shared document is shown on: the document as it stands,
/// kept up as its words come whether or not a page shows it, and let go
/// the moment the sharing ends.
class LiveSession extends ChangeNotifier {
  LiveSession._(
    this._channel,
    this.title,
    this.from,
    this.right, {
    this.asGuest = false,
  }) : _answered = asGuest;

  final OfficeChannel _channel;
  final String title;

  /// The device it comes from.
  String get fromDevice => _channel.peer.deviceId;

  /// Shown to this Folio as a guest, which joined it from an invitation:
  /// opened by the joining, not asked again.
  final bool asGuest;

  /// Whether the user here joined it: until then the sharer is not told
  /// this side is ready, and nothing of the document comes.
  bool get answered => _answered;
  bool _answered;

  /// How long an invitation waits here for an answer.
  static const answerWithin = Duration(minutes: 2);

  /// Joined: the sharer told, the document shown whole.
  void accept() {
    if (_answered || ended) return;
    _answered = true;
    _begun = DateTime.now();
    _say({'tip': 'hazir'});
    notifyListeners();
  }

  /// Not joined: the sharer told so, nothing kept.
  Future<void> decline() async {
    if (ended) return;
    if (!_channel.closed) {
      try {
        await _channel
            .send({'tip': 'reddetti'})
            .timeout(const Duration(seconds: 2), onTimeout: () {});
      } catch (_) {}
    }
    _end();
  }

  /// The device or person it comes from, as they are named here.
  final String from;

  /// What this side may do: the sharer may change it while it is shown.
  LiveRight right;

  /// Whether this side holds the pen: what is written here goes in the
  /// sharer's document.
  bool holding = false;

  /// Who else holds the pen, by name; null while the sharer does.
  String? penWith;

  /// Asked for the pen and not yet given it, nor turned down.
  bool askedPen = false;

  /// Changes written here and sent, not yet said to have gone in.
  int _pending = 0;

  /// The pen's turn this side holds it in, as the sharer counts.
  int _turn = 0;

  /// The sharer turned the asking for the pen down.
  bool refused = false;

  /// Taken whole again after a change could not be put in: nothing is
  /// written here meanwhile.
  bool get syncing => _waitingWhole;

  /// Whether what is typed here now goes to the sharer.
  bool get canWrite => holding && !_waitingWhole && !ended;

  /// The most a change written here may be; a larger one is not sent and
  /// the document is taken whole again.
  static const _maxWrite = 512 * 1024;

  /// The most changes on their way at once.
  static const _maxPending = 256;
  Timer? _selectionSoon;
  ({int base, int extent})? _mySelection;

  /// The document as it stands here; null until shown whole, and after
  /// the end.
  Document? document;
  List<DocBlock> blocks = const [];

  /// Counted up each time [document] is the whole anew: a page shows it
  /// afresh then, and applies [changes] otherwise.
  int whole = 0;
  int _rev = -1;
  bool _waitingWhole = false;

  /// The writer's selection, offsets into the body.
  ({int base, int extent})? selection;

  final _changes = StreamController<Delta>.broadcast();

  /// The talk beside the document, as long as it is shown.
  final chat = ValueNotifier<List<LiveMessage>>(const []);

  /// [text] said to the sharer and those watching, quoting [quote].
  void say(String text, {String? quote}) {
    final t = _said(text, _maxSaid);
    if (t == null || ended || !_answered) return;
    final q = _said(quote, _maxQuote);
    chat.value = _then(
      chat.value,
      LiveMessage(
        from: 'Siz',
        text: t,
        quote: q,
        at: DateTime.now(),
        mine: true,
      ),
    );
    _say({'tip': 'mesaj', 'metin': t, 'alinti': ?q});
  }

  /// The body's changes as they are applied to [document], for a page
  /// showing a copy of it.
  Stream<Delta> get changes => _changes.stream;
  bool ended = false;
  bool get ready => document != null;

  final _assembler = _Assembler();
  StreamSubscription<Map<String, Object?>>? _listen;
  Timer? _pulse;
  DateTime _heard = DateTime.now();

  DateTime _begun = DateTime.now();
  DateTime? _askedAt;

  void _start(Duration heartbeat) {
    _begun = DateTime.now();
    _listen = _channel.messages.listen(
      (raw) {
        _heard = DateTime.now();
        Map<String, Object?>? m;
        try {
          m = _assembler.take(raw);
        } catch (_) {
          _askWhole();
          return;
        }
        try {
          if (m != null) _take(m);
        } catch (_) {
          // A word that cannot be read: the sharing ends, nothing kept.
          _end();
        }
      },
      onDone: _end,
      onError: (Object _) => _end(),
    );
    if (_answered) _say({'tip': 'hazir'});
    _pulse = Timer.periodic(heartbeat, (_) {
      final now = DateTime.now();
      final late = heartbeat * 6;
      final begun = _assembler.begun;
      if (!_answered) {
        // Asked, not yet answered: still there, until it is too late.
        if (now.difference(_heard) > heartbeat * 3.5 ||
            now.difference(_begun) > answerWithin) {
          _end();
        } else {
          _say({'tip': 'nabiz'});
        }
        return;
      }
      if (now.difference(_heard) > heartbeat * 3.5 ||
          // Never shown whole, a whole asked for and not come, a word
          // begun and not finished: not to be waited on for ever.
          (document == null && now.difference(_begun) > late) ||
          (_waitingWhole &&
              _askedAt != null &&
              now.difference(_askedAt!) > late) ||
          (begun != null && now.difference(begun) > late)) {
        _end();
      } else {
        _say({'tip': 'nabiz'});
      }
    });
  }

  void _say(Map<String, Object?> word) {
    if (ended || _channel.closed) return;
    unawaited(_channel.send(word).catchError((Object _) => _end()));
  }

  /// A change that could not be applied: the whole asked for once, and the
  /// changes until it comes let go.
  void _askWhole() {
    if (_waitingWhole) return;
    _waitingWhole = true;
    _askedAt = DateTime.now();
    _say({'tip': 'tamiste'});
    // A page written on is locked meanwhile.
    notifyListeners();
  }

  void _take(Map<String, Object?> m) {
    if (ended) return;
    switch (m['tip']) {
      case 'tam':
        final d = m['delta'], rev = m['rev'];
        if (d is! List || rev is! int) return;
        // An older whole than what is here, overtaken: let go. Not while
        // changes written here wait: the whole is what they went into.
        if (rev < _rev && !_waitingWhole && _pending == 0) return;
        try {
          document = Document.fromDelta(Delta.fromJson(d));
        } catch (_) {
          _end();
          return;
        }
        blocks = DocModelJson.decode(m['bloklar'])?.blocks ?? const [];
        _rev = rev;
        _pending = 0;
        _waitingWhole = false;
        _selectionFrom(m['s']);
        _rightFrom(m['hak']);
        if (m['kalem'] case final Map<String, Object?> pen) _penFrom(pen);
        whole++;
        notifyListeners();
      case 'd':
        final rev = m['rev'], d = m['delta'], doc = document;
        if (rev is! int || d is! List || doc == null || _waitingWhole) return;
        if (rev <= _rev) return;
        // Another's change while this side's are on their way: out of
        // step, taken whole again.
        if (rev != _rev + 1 || _pending > 0) {
          _askWhole();
          return;
        }
        try {
          final change = Delta.fromJson(d);
          doc.compose(change, ChangeSource.remote);
          _rev = rev;
          _changes.add(change);
        } catch (_) {
          _askWhole();
        }
      case 't':
        final i = m['i'];
        final block = DocModelJson.decode(m['blok'])?.blocks.firstOrNull;
        if (i is! int || block == null || i < 0 || i >= blocks.length) return;
        blocks = [...blocks]..[i] = block;
        notifyListeners();
      case 's':
        if (holding) return;
        _selectionFrom(m['s']);
        notifyListeners();
      case 'hak':
        _rightFrom(m['hak']);
        notifyListeners();
      case 'kalem':
        _penFrom(m);
        notifyListeners();
      case 'onay':
        final rev = m['rev'];
        if (rev is! int) return;
        if (_pending == 0 || rev != _rev + 1) {
          // Said of a change this side no longer counts (a whole came
          // between): out of step, taken whole again.
          _askWhole();
          notifyListeners();
          return;
        }
        _pending--;
        _rev = rev;
      case 'red':
        // Not put in: the whole that follows is the document as it is.
        _pending = 0;
        _waitingWhole = true;
        _askedAt = DateTime.now();
        notifyListeners();
      case 'mesaj':
        final t = _said(m['metin'], _maxSaid);
        if (t == null) return;
        final who = _said(m['kim'], 80);
        chat.value = _then(
          chat.value,
          LiveMessage(
            from: who ?? from,
            text: t,
            quote: _said(m['alinti'], _maxQuote),
            at: DateTime.now(),
          ),
        );
      case 'istekred':
        askedPen = false;
        refused = true;
        notifyListeners();
      case 'son':
        _end();
    }
  }

  void _rightFrom(Object? r) {
    final right = LiveRight.values.where((x) => x.name == r).firstOrNull;
    if (right == null) return;
    this.right = right;
    if (right == LiveRight.view) askedPen = false;
  }

  void _penFrom(Map<String, Object?> m) {
    final mine = m['sende'] == true;
    final who = m['kimde'], turn = m['tur'];
    if (turn is int) _turn = turn;
    holding = mine;
    penWith = mine || who is! String || who.isEmpty ? null : who;
    if (mine || penWith != null) askedPen = false;
  }

  /// The pen asked for, if this side may write in turn.
  void askPen() {
    if (ended || right != LiveRight.edit || holding || askedPen) return;
    askedPen = true;
    refused = false;
    _say({'tip': 'kalemiste'});
    notifyListeners();
  }

  /// The pen given back to the sharer.
  void releasePen() {
    if (ended || !holding) return;
    holding = false;
    _say({'tip': 'kalembirak', 'tur': _turn});
    notifyListeners();
  }

  /// [change], written here on [document] while holding the pen: put in
  /// it and sent to the sharer, on the revision it was written on. Not
  /// told on [changes]: the page that wrote it has it.
  void write(Delta change) {
    final doc = document;
    if (!canWrite || doc == null) return;
    final json = change.toJson();
    if (_pending >= _maxPending ||
        utf8.encode(jsonEncode(json)).length > _maxWrite) {
      // Too much at once: not sent, and what is here taken whole again.
      _askWhole();
      notifyListeners();
      return;
    }
    try {
      doc.compose(change, ChangeSource.local);
    } catch (_) {
      _askWhole();
      notifyListeners();
      return;
    }
    final base = _rev + _pending;
    _pending++;
    _say({'tip': 'yaz', 'taban': base, 'tur': _turn, 'delta': json});
  }

  /// Where this side is while it holds the pen, for the others to see;
  /// sent at most a few times a second.
  void selectionMoved(int base, int extent) {
    if (!holding) return;
    _mySelection = (base: base, extent: extent);
    _selectionSoon ??= Timer(const Duration(milliseconds: 120), () {
      _selectionSoon = null;
      final sel = _mySelection;
      if (sel == null || !holding) return;
      _say({
        'tip': 's',
        'tur': _turn,
        's': [sel.base, sel.extent],
      });
    });
  }

  void _selectionFrom(Object? s) {
    if (s is List && s.length == 2 && s[0] is int && s[1] is int) {
      selection = (base: s[0] as int, extent: s[1] as int);
    }
  }

  /// The end: the document let go here, nothing of it kept.
  void _end() {
    if (ended) return;
    ended = true;
    holding = false;
    _selectionSoon?.cancel();
    _pulse?.cancel();
    unawaited(_listen?.cancel());
    if (!_channel.closed) unawaited(_channel.close());
    document = null;
    blocks = const [];
    selection = null;
    chat.value = const [];
    _assembler.clear();
    unawaited(_changes.close());
    LiveShare.instance._gone(this);
    notifyListeners();
  }

  /// Seen no more here.
  Future<void> leave() async {
    if (!ended && !_channel.closed) {
      try {
        await _channel
            .send({'tip': 'ayrildi'})
            .timeout(const Duration(seconds: 2), onTimeout: () {});
      } catch (_) {}
    }
    _end();
  }
}

/// The documents shared with this device now.
class LiveShare {
  LiveShare._();
  static final instance = LiveShare._();

  final incoming = ValueNotifier<List<LiveSession>>(const []);

  /// Whether [listen] was called: in Folio's main window alone, where the
  /// network is.
  bool listening = false;

  /// How often a viewer and the sharer tell each other they are there.
  Duration heartbeat = const Duration(seconds: 10);

  /// Listened for on [network]: from the person's own devices, and from
  /// the office's members; from no one else (the network lets no one
  /// else open a channel at all).
  void listen(OfficeNetwork network) {
    listening = true;
    network.streams[liveKind] =
        (ch, first, {required own, required member, required guest}) async {
          final from = ch.peer.deviceId;
          // A device known by a code, neither the person's nor the
          // office's: asked first, as the others are.
          final known = !own && !member && !guest && network.isKnown(from);
          // A guest's host only when this Folio joined it, as a guest.
          if (!own &&
              !member &&
              !known &&
              !(guest && network.joinedAsGuest(from))) {
            await ch.close();
            return;
          }
          final name = own
              ? [
                  ...network.ownKnown
                      .where((d) => d.deviceId == from)
                      .map((d) => d.device),
                  ...network.ownOnline
                      .where((p) => p.deviceId == from)
                      .map((p) => p.device),
                ].where((n) => n.trim().isNotEmpty).firstOrNull
              : member
              ? network.ledger.member(from)?.name
              : known
              ? [
                  ...network.known
                      .where((d) => d.deviceId == from)
                      .expand((d) => [d.name, d.device]),
                  network.peerNamed(from) ?? '',
                ].where((n) => n.trim().isNotEmpty).firstOrNull
              : network.peerNamed(from);
          final session = LiveSession._(
            ch,
            '${first['baslik'] ?? 'Belge'}',
            (name ?? '').isEmpty
                ? (own ? 'Diğer cihazınız' : 'Bir meslektaşınız')
                : name!,
            LiveRight.values
                    .where((r) => r.name == first['izin'])
                    .firstOrNull ??
                LiveRight.view,
            asGuest: guest && !own && !member && !known,
          );
          incoming.value = [...incoming.value, session];
          if (guest && !own && !member && !known) {
            // Its host forgotten with it: nothing of the guest stays. Only
            // the grant it came under, not one a later joining made.
            final grant = network.guestGrant(from);
            session.addListener(() {
              if (session.ended && grant != null) {
                unawaited(network.forgetGuest(from, grant));
              }
            });
          }
          session._start(heartbeat);
        };
  }

  /// A document shared from another office, joined by its code: [first]
  /// is the sharer's word letting this side in (live_remote.dart).
  LiveSession joinRemote(OfficeChannel ch, Map<String, Object?> first) {
    final from = '${first['ad'] ?? ''}'.trim();
    final session = LiveSession._(
      ch,
      '${first['baslik'] ?? 'Belge'}',
      from.isEmpty ? 'Paylaşan' : from,
      LiveRight.values.where((r) => r.name == first['izin']).firstOrNull ??
          LiveRight.view,
      asGuest: true,
    );
    incoming.value = [...incoming.value, session];
    session._start(heartbeat);
    return session;
  }

  void _gone(LiveSession s) {
    incoming.value = [
      for (final x in incoming.value)
        if (!identical(x, s)) x,
    ];
  }
}
