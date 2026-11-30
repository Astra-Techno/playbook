import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  test('frozen only between the freeze dates, both days included', () {
    final now = DateTime(2026, 11, 28, 18);
    expect(frozenUntil('2026-11-25', '2026-12-08', now: now), DateTime(2026, 12, 8));
    expect(frozenUntil('2026-11-28', '2026-11-28', now: now), DateTime(2026, 11, 28));
    expect(frozenUntil('2026-11-01', '2026-11-27', now: now), isNull);
    expect(frozenUntil('2026-11-29', '2026-12-05', now: now), isNull);
    expect(frozenUntil(null, null, now: now), isNull);
  });
}
