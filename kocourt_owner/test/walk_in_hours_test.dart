import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/walk_in_fields.dart';

void main() {
  test('offers open hours only and marks booked or closed hours', () {
    final hours = walkInHours(
      date: '2026-12-19',
      openTime: '06:00:00',
      closeTime: '22:00:00',
      busy: [('2026-12-19 12:00:00', '2026-12-19 14:00:00')],
    );
    expect(hours.first.hour, 6);
    expect(hours.last.hour, 21);
    expect([for (final h in hours) if (h.taken) h.hour], [12, 13]);
  });

  test('default hour is the next free one today, else the first free', () {
    final hours = walkInHours(date: '2026-12-19', openTime: '06:00', closeTime: '10:00',
        busy: [('2026-12-19 07:00:00', '2026-12-19 08:00:00')]);
    expect(defaultWalkInHour(hours, date: '2026-12-19', now: DateTime(2026, 12, 19, 7, 30)), 8);
    expect(defaultWalkInHour(hours, date: '2026-12-19', now: DateTime(2026, 12, 19, 3)), 6);
    expect(defaultWalkInHour(hours, date: '2026-12-20', now: DateTime(2026, 12, 19, 9)), 6);
  });

  test('hour labels read as a clock', () {
    expect(hourLabel(0), '12 AM');
    expect(hourLabel(5), '5 AM');
    expect(hourLabel(12), '12 PM');
    expect(hourLabel(21), '9 PM');
  });

  test('owner list puts upcoming first, soonest first, then past newest first', () {
    final now = DateTime(2026, 12, 18, 12);
    final rows = [
      {'id': 1, 'start_time': '2026-12-10 09:00:00', 'end_time': '2026-12-10 10:00:00'},
      {'id': 2, 'start_time': '2026-12-25 09:00:00', 'end_time': '2026-12-25 10:00:00'},
      {'id': 3, 'start_time': '2026-12-18 18:00:00', 'end_time': '2026-12-18 19:00:00'},
      {'id': 4, 'start_time': '2026-12-17 09:00:00', 'end_time': '2026-12-17 10:00:00'},
    ];
    expect([for (final b in ownerBookingOrder(rows, now: now)) b['id']], [3, 2, 4, 1]);
  });

  test('a booking that is over reads completed only once marked as came', () {
    final now = DateTime(2026, 12, 18, 12);
    expect(ownerBookingStatus({'status': 'confirmed', 'end_time': '2026-12-17 10:00:00'}, now: now), 'not_marked',
        reason: 'over, but nobody marked that they came: not completed');
    expect(ownerBookingStatus({'status': 'confirmed', 'attendance': 'checked_in', 'end_time': '2026-12-17 10:00:00'}, now: now), 'completed');
    expect(ownerBookingStatus({'status': 'confirmed', 'attendance': 'done', 'end_time': '2026-12-17 10:00:00'}, now: now), 'completed');
    expect(ownerBookingStatus({'status': 'confirmed', 'attendance': 'no_show', 'end_time': '2026-12-19 10:00:00'}, now: now), 'no_show');
    expect(lateMarkOpen({'end_time': '2026-12-17 10:00:00'}, now), isTrue);
    expect(lateMarkOpen({'end_time': '2026-12-01 10:00:00'}, now), isFalse, reason: 'more than a week ago');
    expect(lateMarkOpen({'end_time': '2026-12-19 10:00:00'}, now), isFalse, reason: 'not over yet');
    expect(ownerBookingStatus({'status': 'confirmed', 'end_time': '2026-12-19 10:00:00'}, now: now), 'confirmed');
    expect(ownerBookingStatus({'status': 'cancelled', 'end_time': '2026-12-17 10:00:00'}, now: now), 'cancelled');
    expect(ownerBookingStatus({'status': 'confirmed', 'attendance': 'no_show', 'end_time': '2026-12-17 10:00:00'}, now: now), 'no_show');
  });

  test('calendar day: cancelled bookings go last and are counted apart', () {
    final rows = [
      {'id': 1, 'status': 'cancelled', 'start_time': '2026-12-18 09:00:00'},
      {'id': 2, 'status': 'confirmed', 'start_time': '2026-12-18 18:00:00'},
      {'id': 3, 'status': 'confirmed', 'start_time': '2026-12-18 07:00:00'},
    ];
    expect(calendarDayOrder(rows).map((r) => r['id']), [3, 2, 1]);
    expect(calendarDayCounts(rows), (2, 1));
    expect(calendarDayCounts([rows.first]), (0, 1));
  });
}
