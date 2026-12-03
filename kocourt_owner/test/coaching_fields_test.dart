import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/coaching_fields.dart';

void main() {
  test('a class keeps the instructor and drops a phone number', () {
    final rows = coachingRows({
      'sessions': [
        {
          'id': 3,
          'title': 'Morning drills',
          'instructor_name': 'Ada',
          'capacity': 2,
          'start_time': '2026-12-01 06:00:00',
          'end_time': '2026-12-01 07:00:00',
          'status': 'scheduled',
          'enrollments': [
            {'id': 1, 'display_name': 'Bo', 'phone': '9999900000', 'attendance': null, 'state': 'enrolled'},
          ],
        },
      ],
    });
    expect(rows, hasLength(1));
    expect(coachingLine(rows.first, now: DateTime(2026, 11, 20)), 'Scheduled · Ada · 1 of 2 · Tue 1 Dec · 6–7 AM');
    final players = rows.first['enrollments'] as List;
    expect((players.first as Map).containsKey('phone'), isFalse);
    expect(
      coachingBody(
        title: ' Morning drills ',
        instructor: 'Ada',
        capacity: '2',
        start: '2026-12-01 06:00:00',
        end: '2026-12-01 07:00:00',
      )?['capacity'],
      2,
    );
    expect(coachingBody(title: 'Drills', instructor: 'Ada', capacity: '0', start: '2026-12-01 06:00:00', end: '2026-12-01 07:00:00'), isNull);
    expect(enrollmentBody(' Bo '), {'display_name': 'Bo'});
    expect(attendanceBody('present'), {'attendance': 'present'});
    expect(attendanceBody('late'), isNull);
  });

  test('a class fee goes on the body and shows per player', () {
    final body = coachingBody(title: 'Yoga', instructor: 'Asha', capacity: '12', start: '2026-12-01 06:00:00', end: '2026-12-01 07:00:00', fee: '300');
    expect(body?['fee'], 300);
    expect(coachingBody(title: 'Yoga', instructor: 'Asha', capacity: '12', start: '2026-12-01 06:00:00', end: '2026-12-01 07:00:00')?['fee'], 0);
    expect(coachingBody(title: 'Yoga', instructor: 'Asha', capacity: '12', start: '2026-12-01 06:00:00', end: '2026-12-01 07:00:00', fee: '-1'), isNull);
    expect(classFeeLabel({'fee_amount': 300, 'paid_method': null}), '₹300 due');
    expect(classFeeLabel({'fee_amount': 300, 'paid_method': 'cash'}), 'Paid · cash');
    expect(classFeeLabel({'fee_amount': 0}), isNull);
  });
}
