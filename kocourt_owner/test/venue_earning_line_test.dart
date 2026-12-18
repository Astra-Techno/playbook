import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/venue_earnings_screen.dart';

void main() {
  final now = DateTime(2026, 12, 18, 12);

  test('a booking line names the space and the time, not a raw timestamp', () {
    final line = venueEarningLine({'space_name': 'Court 2', 'start_time': '2026-12-17 10:00:00', 'end_time': '2026-12-17 11:00:00'}, now: now);
    expect(line, 'Court 2 · Yesterday · 10–11 AM');
  });

  test('no space means the whole venue; no time leaves no stray dot', () {
    expect(venueEarningLine({'space_name': null, 'start_time': '2026-12-18 18:00:00', 'end_time': '2026-12-18 19:30:00'}, now: now),
        'Whole venue · Today · 6–7:30 PM');
    expect(venueEarningLine({}, now: now), 'Whole venue');
  });
}
