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

  String? note(Object? type, {bool on = true}) => peakAccessNote(membersOnly: on, morning: '5–9 AM', evening: '5–9 PM', memberSlotType: type);

  test('peak note matches what the membership opens', () {
    expect(note(null, on: false), isNull);
    expect(note('full_day', on: false), isNull);
    expect(note(null), 'Peak hours (5–9 AM and 5–9 PM) are for members of this venue.');
    expect(note('full_day'), startsWith('Your membership covers peak hours'));
    expect(note('unlimited'), startsWith('Your membership covers peak hours'));
    expect(note('morning'), contains('evening peak (5–9 PM) needs an evening plan'));
    expect(note('evening'), contains('morning peak (5–9 AM) needs a morning plan'));
  });

  test('membershipCovers mirrors the backend', () {
    expect(membershipCovers('full_day', 'evening'), isTrue);
    expect(membershipCovers('morning', 'morning'), isTrue);
    expect(membershipCovers('morning', 'evening'), isFalse);
    expect(membershipCovers(null, 'morning'), isFalse);
  });
}
