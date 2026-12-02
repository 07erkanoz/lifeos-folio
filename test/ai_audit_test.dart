import 'package:evrak_convert/services/ai/ai_audit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a rewrite takes the place of the answer only when it kept it', () {
    final first = 'Gerekçe. ' * 100;
    expect(AnswerAudit.keeps(first, 'Gerekçe düzeltildi. ' * 60), isTrue);
    // Cut to a third to fix one citation: the first stays.
    expect(AnswerAudit.keeps(first, 'Kısa cevap. ' * 25), isFalse);
    expect(AnswerAudit.keeps(first, '  '), isFalse);
    expect(AnswerAudit.keeps('Kısa.', 'Kısa ve doğru.'), isTrue);
  });
}
