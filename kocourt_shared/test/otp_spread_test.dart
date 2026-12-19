import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/widgets/forms/app_otp_row.dart';

void main() {
  test('a second digit typed before the focus moved goes to the next box', () {
    final r = otpSpread(['12', '', '', ''], 0, '12', 4);
    expect(r.boxes, ['1', '2', '', '']);
    expect(r.focus, 2);
  });

  test('a pasted or autofilled code fills every box', () {
    final r = otpSpread(['1234', '', '', ''], 0, '1234', 4);
    expect(r.boxes, ['1', '2', '3', '4']);
    expect(r.focus, 3);
  });

  test('one digit moves on; clearing a box moves back', () {
    expect(otpSpread(['1', '', '', ''], 0, '1', 4).focus, 1);
    final back = otpSpread(['1', '', '', ''], 1, '', 4);
    expect(back.boxes, ['1', '', '', '']);
    expect(back.focus, 0);
  });
}
