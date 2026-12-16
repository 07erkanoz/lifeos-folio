import 'package:evrak_convert/ui/theme/app_text_scaler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android 14's large type: small text doubled, headings grown less.
class _Nonlinear extends TextScaler {
  const _Nonlinear();
  @override
  double scale(double fontSize) =>
      fontSize <= 14 ? fontSize * 2 : fontSize + 14;
  @override
  double get textScaleFactor => 2;
}

void main() {
  test('Folio\'s size goes on top of the system\'s, size by size', () {
    const scaler = AppTextScaler(_Nonlinear(), 1.2);
    expect(scaler.scale(10), closeTo(24, 1e-9));
    expect(scaler.scale(14), closeTo(33.6, 1e-9));
    // A heading keeps the system's smaller growth; one factor made it 67.2.
    expect(scaler.scale(28), closeTo(50.4, 1e-9));
  });

  test('on a linear system it is the product of the two', () {
    const scaler = AppTextScaler(TextScaler.linear(1.5), 1.2);
    expect(scaler.scale(10), closeTo(18, 1e-9));
    expect(scaler.clamp(maxScaleFactor: 1.5).scale(10), closeTo(15, 1e-9));
  });

  test('equal when made from the same parts', () {
    expect(
      const AppTextScaler(TextScaler.linear(1.3), 1.1),
      const AppTextScaler(TextScaler.linear(1.3), 1.1),
    );
    expect(
      const AppTextScaler(TextScaler.linear(1.3), 1.1),
      isNot(const AppTextScaler(TextScaler.linear(1.3), 1.2)),
    );
  });
}
