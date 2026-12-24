import '../../quill_delta.dart';
import 'document.dart';
import 'structs/doc_change.dart';
import 'structs/history_changed.dart';

class History {
  History({
    this.ignoreChange = false,
    this.interval = 400,
    this.maxStack = 1000,
    this.userOnly = false,
    this.lastRecorded = 0,
  });

  HistoryStack stack = HistoryStack.empty();

  bool get hasUndo => stack.undo.isNotEmpty;

  bool get hasRedo => stack.redo.isNotEmpty;

  /// used for disable redo or undo function
  bool ignoreChange;

  int lastRecorded;

  /// Collaborative editing's conditions should be true
  final bool userOnly;

  ///max operation count for undo
  final int maxStack;

  ///record delay
  final int interval;

  void handleDocChange(DocChange docChange) {
    if (ignoreChange) return;
    if (!userOnly || docChange.source == ChangeSource.local) {
      record(docChange.change, docChange.before, docChange.source);
    } else {
      transform(docChange.change);
    }
  }

  void clear() {
    stack.clear();
  }

  /// Where the last recorded change came from (Folio): a change from
  /// elsewhere is not undone together with one made here.
  ChangeSource? _lastSource;

  /// FOLIO PATCH: what was typed last, while the next letter may join it.
  /// Quill made a step of every 400 ms, so Ctrl+Z took back three or four
  /// letters at a time and a hundred steps were forty seconds of typing.
  /// Letters typed one after another are one step, until the typist stops
  /// for a while, goes elsewhere, or [_Typed.enough] is written and a new
  /// word begins.
  _Typed? _typed;
  int _lastAt = 0;

  /// How long a pause between two letters ends a step, in milliseconds.
  static const typingPause = 1500;

  void record(Delta change, Delta before, [ChangeSource? source]) {
    if (change.isEmpty) return;
    stack.redo.clear();
    var undoDelta = change.invert(before);
    final timeStamp = DateTime.now().millisecondsSinceEpoch;
    final sameSource = source == _lastSource;
    _lastSource = source;

    final typed = _Typed.of(change);
    final last = sameSource && stack.undo.isNotEmpty ? _typed : null;
    final since = timeStamp - _lastAt;
    final goesOn = last != null &&
        (typed != null
            ? since < typingPause && last.continuedBy(typed)
            // The look of a letter just typed (Ctrl+B, then the letter) is
            // recorded after it, as a change of its own.
            : since < 50 && last.styledBy(change));
    _lastAt = timeStamp;
    if (typed != null) {
      _typed = goesOn ? last.joined(typed) : typed;
    } else if (!goesOn) {
      _typed = null;
    }

    if ((goesOn || lastRecorded + interval > timeStamp) &&
        stack.undo.isNotEmpty &&
        sameSource) {
      final lastDelta = stack.undo.removeLast();
      undoDelta = undoDelta.compose(lastDelta);
    } else {
      lastRecorded = timeStamp;
    }

    if (undoDelta.isEmpty) return;
    stack.undo.add(undoDelta);

    if (stack.undo.length > maxStack) {
      stack.undo.removeAt(0);
    }
  }

  ///
  ///It will override pre local undo delta,replaced by remote change
  ///
  void transform(Delta delta) {
    _typed = null;
    transformStack(stack.undo, delta);
    transformStack(stack.redo, delta);
  }

  void transformStack(List<Delta> stack, Delta delta) {
    for (var i = stack.length - 1; i >= 0; i -= 1) {
      final oldDelta = stack[i];
      stack[i] = delta.transform(oldDelta, true);
      delta = oldDelta.transform(delta, false);
      if (stack[i].length == 0) {
        stack.removeAt(i);
      }
    }
  }

  HistoryChanged _change(Document doc, List<Delta> source, List<Delta> dest) {
    if (source.isEmpty) {
      return const HistoryChanged(false, 0);
    }
    final delta = source.removeLast();
    _typed = null;
    // FOLIO PATCH: the caret goes to the end of the last text put back or
    // taken away. Quill summed every op, so it went to the end of whatever
    // was only formatted after it too, often another paragraph.
    int? len;
    var at = 0;
    for (final op in delta.toList()) {
      if (op.isDelete) {
        len = at;
        continue;
      }
      at += op.length ?? 0;
      if (op.isInsert) len = at;
    }
    final base = Delta.from(doc.toDelta());
    final inverseDelta = delta.invert(base);
    dest.add(inverseDelta);
    lastRecorded = 0;
    ignoreChange = true;
    doc.compose(delta, ChangeSource.local);
    ignoreChange = false;
    return HistoryChanged(true, len);
  }

  HistoryChanged undo(Document doc) {
    return _change(doc, stack.undo, stack.redo);
  }

  HistoryChanged redo(Document doc) {
    return _change(doc, stack.redo, stack.undo);
  }
}

/// A letter, or a run of them, typed or deleted in one place (Folio).
class _Typed {
  const _Typed(this.start, this.end, this.last, {required this.deleted});

  /// The text written, or where the text deleted was.
  final int start, end;

  /// The last character typed.
  final String last;
  final bool deleted;

  /// How much one step holds before the next word starts another.
  static const enough = 40;

  static _Typed? of(Delta change) {
    var at = 0;
    _Typed? found;
    for (final op in change.toList()) {
      if (op.isRetain) {
        if (op.attributes != null) return null;
        at += op.length!;
        continue;
      }
      if (found != null) return null;
      if (op.isDelete) {
        if (op.length! > 2) return null;
        found = _Typed(at, at + op.length!, '', deleted: true);
        continue;
      }
      final text = op.data;
      if (text is! String || text.length > 2 || text.contains('\n')) {
        return null;
      }
      at += text.length;
      found = _Typed(at - text.length, at, text, deleted: false);
    }
    return found;
  }

  bool continuedBy(_Typed next) {
    if (next.deleted != deleted) return false;
    if (deleted) {
      if (end - start >= enough) return false;
      // Backspace goes back from it, Delete takes from the same place.
      return next.end == start || next.start == start;
    }
    if (next.start != end) return false;
    final word = last.trim().isEmpty && next.last.trim().isNotEmpty;
    return !word || end - start < enough;
  }

  _Typed joined(_Typed next) => deleted
      ? _Typed(next.start, next.start + (end - start) + (next.end - next.start),
          '',
          deleted: true)
      : _Typed(start, next.end, next.last, deleted: false);

  /// Whether [change] does no more than set the look of the last letter.
  bool styledBy(Delta change) {
    if (deleted) return false;
    final ops = change.toList();
    if (ops.isEmpty || ops.any((op) => !op.isRetain)) return false;
    final to = ops.fold<int>(0, (n, op) => n + op.length!);
    return ops.last.attributes != null &&
        to == end &&
        to - ops.last.length! >= start &&
        ops.take(ops.length - 1).every((op) => op.attributes == null);
  }
}

class HistoryStack {
  HistoryStack.empty() : undo = [], redo = [];

  List<Delta> undo;
  List<Delta> redo;

  void clear() {
    undo.clear();
    redo.clear();
  }
}
