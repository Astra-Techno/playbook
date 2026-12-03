import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

String typed(String old, String next) => const IndianMobileFormatter()
    .formatEditUpdate(TextEditingValue(text: old), TextEditingValue(text: next))
    .text;

void main() {
  test('phone field keeps 10 digits however they arrive', () {
    expect(typed('', '+91 98765 43210'), '9876543210');
    expect(typed('', '091-98765-43210'), '9876543210');
    expect(typed('', '098765 43210'), '9876543210');
    expect(typed('', 'abc98765'), '98765');
    expect(typed('9876543210', '98765432101'), '9876543210', reason: 'an 11th digit is refused');
    expect(typed('', '1234567890123'), '', reason: 'a long paste that is not +91 is refused');
  });

  test('submitted numbers with extra digits are rejected, not cut', () {
    expect(normalizeIndianMobile('+91 98765 43210'), '9876543210');
    expect(() => normalizeIndianMobile('98765432101'), throwsA(isA<PhoneFieldError>()));
  });
}
