import 'package:flutter/widgets.dart';

/// The system's text scaling with the size the lawyer chose for Folio's
/// words on top. The system's scaling is kept as it is, size by size: on
/// Android 14 and later large type grows small text more than headings,
/// and turning it into one factor (its scale of 14) made headings too
/// large and small labels too small.
@immutable
class AppTextScaler extends TextScaler {
  const AppTextScaler(this.system, this.factor);

  final TextScaler system;
  final double factor;

  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is AppTextScaler &&
      other.system == system &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(system, factor);

  @override
  String toString() => 'AppTextScaler($system × $factor)';
}
