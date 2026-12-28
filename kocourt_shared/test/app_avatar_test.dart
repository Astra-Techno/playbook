import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  test('avatar initials: first and last word, up to two letters', () {
    expect(AppAvatar.initialsOf('Ravi Kumar'), 'RK');
    expect(AppAvatar.initialsOf('  mathavan  '), 'M');
    expect(AppAvatar.initialsOf('S. R. Lakshmi Narayanan'), 'SN');
    expect(AppAvatar.initialsOf('Karthik Raja'), 'KR');
    expect(AppAvatar.initialsOf(''), '?');
  });
}
