import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/court_details/slot_block.dart';

void main() {
  test('today hides hours that have already started', () {
    final now = DateTime(2026, 11, 7, 19, 12);
    expect(slotStartHasPassed('2026-11-07', 18, now), isTrue);
    expect(slotStartHasPassed('2026-11-07', 19, now), isTrue);
    expect(slotStartHasPassed('2026-11-07', 20, now), isFalse);
    expect(slotStartHasPassed('2026-11-08', 8, now), isFalse);
  });
}
