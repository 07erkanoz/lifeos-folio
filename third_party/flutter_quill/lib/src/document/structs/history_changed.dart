import 'package:flutter/foundation.dart' show immutable;

@immutable
class HistoryChanged {
  const HistoryChanged(
    this.changed,
    this.len,
  );

  final bool changed;

  /// FOLIO PATCH: where the caret goes, the end of the text the step put
  /// back or took away; null where it only changed how text looks, and the
  /// selection stays as it is.
  final int? len;
}
