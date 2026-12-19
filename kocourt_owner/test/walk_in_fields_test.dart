import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/walk_in_fields.dart';

void main() {
  test('walk-in body is a full datetime and a guest name', () {
    expect(
      walkInBody(
        courtId: 4,
        date: '2026-10-31',
        startHour: 18,
        guestName: ' Asha ',
        guestPhone: '9000000000',
        spaceId: 8,
        spaceRequired: true,
      ),
      {
        'court_id': 4,
        'sub_court_id': 8,
        'start_time': '2026-10-31 18:00:00',
        'end_time': '2026-10-31 19:00:00',
        'guest_name': 'Asha',
        'guest_phone': '9000000000',
        'type': 'hourly',
        'collection_method': 'pay_at_venue',
      },
    );
    expect(
      walkInBody(
        courtId: 4,
        date: '2026-10-31',
        startHour: 18,
        guestName: 'Asha',
        guestPhone: '+91 90000 00000',
      )['guest_phone'],
      '9000000000',
    );
    expect(
      walkInBody(
        courtId: 4,
        date: '2026-10-31',
        startHour: 18,
        guestName: 'Asha',
        guestPhone: '',
      )['guest_phone'],
      '',
    );
  });

  test('the last hour ends at midnight', () {
    final body = walkInBody(
      courtId: 4,
      date: '2026-10-31',
      startHour: 23,
      guestName: 'Asha',
    );
    expect(body['end_time'], '2026-11-01 00:00:00');
    expect(body.containsKey('user_id'), isFalse);
    expect(body.containsKey('date'), isFalse);
  });

  test('a venue with spaces requires one', () {
    expect(
      () => walkInBody(
        courtId: 4,
        date: '2026-10-31',
        startHour: 9,
        guestName: 'Asha',
        spaceRequired: true,
      ),
      throwsA(isA<WalkInFieldError>()),
    );
  });

  test('busy days come from busy_days', () {
    expect(busyDayNumbers({'busy_days': [1, '4', 0]}), {1, 4});
    expect(busyDayNumbers({'days': [3]}), isEmpty);
  });

  test('a move keeps the stored price off the payload', () {
    expect(
      rescheduleBody(date: '2026-11-02', startHour: 9),
      {'start_time': '2026-11-02 09:00:00', 'end_time': '2026-11-02 10:00:00'},
    );
  });

  test('a move keeps the booking length', () {
    expect(
      rescheduleBody(date: '2026-11-02', startHour: 18, minutes: 120),
      {'start_time': '2026-11-02 18:00:00', 'end_time': '2026-11-02 20:00:00'},
    );
    expect(bookingMinutes({'start_time': '2026-11-02 18:00:00', 'end_time': '2026-11-02 19:30:00'}), 90);
    expect(bookingMinutes({'start_time': 'x'}), 60);
  });

  test('week occupancy counts a start date and a yearly closure', () {
    expect(
      rowsOnDate([
        {'start_time': '2026-11-02 09:00:00'},
        {'start_time': '2026-11-02 18:00:00'},
      ], '2026-11-02'),
      2,
    );
    expect(
      rowsOnDate([
        {'start_time': '2020-11-03 18:00:00', 'repeat_annually': 1},
      ], '2026-11-03', annual: true),
      1,
    );
  });

  test('a walk-in shows the guest name', () {
    expect(bookingPerson({'guest_name': 'Asha', 'user_name': ''}), 'Asha');
    expect(bookingPerson({'user_name': 'Ravi'}), 'Ravi');
  });

  test('a past hour is marked for billing on the sheet', () {
    final now = DateTime(2026, 11, 19, 15, 30);
    expect(walkInStartHasPassed('2026-11-19', 14, now), isTrue);
    expect(walkInStartHasPassed('2026-11-19', 16, now), isFalse);
  });

  test('a finished walk-in with check-in shows recorded after play', () {
    final now = DateTime(2026, 11, 19, 15, 30);
    expect(
      recordedAfterPlayLabel({
        'guest_name': 'Asha',
        'attendance': 'checked_in',
        'end_time': '2026-11-19 15:00:00',
      }, now),
      'Recorded after play',
    );
    expect(
      recordedAfterPlayLabel({
        'guest_name': 'Asha',
        'attendance': 'checked_in',
        'end_time': '2026-11-19 16:00:00',
      }, now),
      isNull,
    );
    expect(
      recordedAfterPlayLabel({
        'user_name': 'Ravi',
        'attendance': 'checked_in',
        'end_time': '2026-11-19 15:00:00',
      }, now),
      isNull,
    );
  });

  test('a walk-in records how the price is taken', () {
    final body = walkInBody(
      courtId: 4,
      date: '2026-11-02',
      startHour: 10,
      guestName: 'Asha',
      collectionMethod: 'cash',
    );
    expect(body['collection_method'], 'cash');
    expect(collectionLabel('pay_at_venue'), 'Pay at venue');
    expect(collectionLabel('external_upi'), 'External UPI');
    expect(collectionLabel(null), isNull);
    expect(bookingDay(DateTime(2026, 11, 5)), '2026-11-05');
    expect(spaceRows({'sub_courts': [{'id': 3, 'name': 'Court 1'}]}).single['name'], 'Court 1');
    expect(spaceRows({}), isEmpty);
    expect(
      () => walkInBody(
        courtId: 4,
        date: '2026-11-02',
        startHour: 10,
        guestName: 'Asha',
        collectionMethod: 'card',
      ),
      throwsA(isA<WalkInFieldError>()),
    );
  });

  test('weekly walk-in repeats the same weekday', () {
    // 2026-11-02 is a Monday.
    final body = walkInBody(courtId: 4, date: '2026-11-02', startHour: 18, guestName: 'Asha');
    final weekly = weeklyWalkInBody(body, weeks: 4);
    expect(weekly['recurrence_days'], [1]);
    expect(weekly['recurrence_end_date'], '2026-11-23');
    expect(weekly['guest_name'], 'Asha');
    expect(() => weeklyWalkInBody(body, weeks: 1), throwsA(isA<WalkInFieldError>()));
  });

  test('weekly walk-in at 11 PM keeps its midnight end', () {
    // The server keeps the next-day end for each date (BUG-009).
    final lastHour = walkInBody(courtId: 4, date: '2026-11-02', startHour: 23, guestName: 'Asha');
    expect(lastHour['end_time'], '2026-11-03 00:00:00');
    final weekly = weeklyWalkInBody(lastHour, weeks: 4);
    expect(weekly['recurrence_days'], [1]);
    expect(weekly['recurrence_end_date'], '2026-11-23');
  });

  test('bookings tab lists owned and staffed venues once, newest first', () {
    final merged = mergeBookingRows(
      [{'id': 1, 'start_time': '2026-11-02 10:00:00'}],
      [{'id': 1, 'start_time': '2026-11-02 10:00:00'}, {'id': 2, 'start_time': '2026-11-03 09:00:00'}],
    );
    expect(merged.map((r) => r['id']), [2, 1]);
  });

  test('the hour range reads like a clock', () {
    expect(hourRangeLabel(5), '5–6 AM');
    expect(hourRangeLabel(11), '11 AM–12 PM');
    expect(hourRangeLabel(23), '11 PM–12 AM');
  });

  test('day prices come back as hour to price, or null', () {
    expect(walkInPrices({'prices': [0, 0, 0, 0, 0, 600, 800]}), {5: 600.0, 6: 800.0});
    expect(walkInPrices({'prices': {'7': '450.00'}}), {7: 450.0});
    expect(walkInPrices(null), isNull);
    expect(walkInPrices({'prices': []}), isNull);
  });
}
