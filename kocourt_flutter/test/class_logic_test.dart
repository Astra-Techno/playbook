import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/sections_logic.dart';
import 'package:kocourt/screens/places/appointment_logic.dart' show appointmentTab;
import 'package:kocourt/screens/places/class_logic.dart';

void main() {
  final batch = {
    'id': 15,
    'name': 'Class 10 Maths',
    'for_whom': 'Class 10, state board',
    'when': 'Mon, Wed, Fri, 5–6 PM',
    'left': 12,
    'fee': 1300,
    'mode': 'place',
    'starts_on': null,
    'status': 'open',
    'next': {'start': '2026-12-28 17:00:00', 'end': '2026-12-28 18:00:00'},
  };

  test('only open batches show on a business page', () {
    final page = {
      'class': {
        'batches': [
          batch,
          {...batch, 'id': 16, 'status': 'closed'},
        ],
      },
    };
    expect(openBatches(page).map((b) => b['id']), [15]);
    expect(openBatches({'class': null}), isEmpty);
    expect(isClassBusiness('carnatic_music'), isTrue);
    expect(classKindsOf({
      'categories': [
        {'key': 'tuition', 'model': 'class', 'bookable': true},
        {'key': 'salon', 'model': 'appointment', 'bookable': true},
      ],
    }).map((c) => c['key']), ['tuition']);
    expect(appointmentTab('spoken_english'), 'Spoken English');
  });

  test('a batch in words: who, where, seats and fee', () {
    expect(batchFacts(batch), 'Class 10, state board · At the class · 12 seats left');
    expect(batchFacts({...batch, 'for_whom': null, 'mode': 'online', 'left': 1}), 'Online · 1 seat left');
    expect(seatsLeft({'left': 0}), 'Full');
    expect(monthlyFee(1300), '₹1,300 a month');
    expect(monthlyFee(0), 'Free');
    expect(classFromPrice(800), 'From ₹800 a month');
    expect(classFromPrice(null), isNull);
    expect(classSeatsLine({'batches': 2, 'with_seats': 2}), '2 batches with seats');
    expect(classSeatsLine({'batches': 2, 'with_seats': 0}), 'All batches full');
  });

  test('the first fee is due on joining, or when the batch starts', () {
    final today = DateTime(2026, 12, 25);
    expect(firstFeeDay(batch, today: today), DateTime(2026, 12, 25));
    expect(joinFeeLine(batch, today: today), 'Pay ₹1,300 at the class today, then on the 25th of each month.');
    final later = {...batch, 'starts_on': '2027-01-04'};
    expect(firstFeeDay(later, today: today), DateTime(2027, 1, 4));
    expect(joinFeeLine(later, today: today), contains('then on the 4th of each month'));
    expect(joinFeeLine(batch, today: DateTime(2027, 1, 31)), contains('on the 28th'));
    expect(joinFeeLine({...batch, 'fee': 0}, today: today), 'There is no fee for this batch.');
  });

  test('joining checks the student', () {
    expect(joinBody(student: '  Anu   R ', age: '9').body, {'student_name': 'Anu R', 'student_age': 9});
    expect(joinBody(student: 'Anu', age: '').body, {'student_name': 'Anu', 'student_age': null});
    expect(joinBody(student: 'A', age: '').error, "Enter the student's name");
    expect(joinBody(student: 'Anu', age: '120').error, 'Age: 2 to 99, or leave it out');
  });

  test("a student's fee and state", () {
    final now = DateTime(2026, 12, 25, 10);
    final s = {'state': 'active', 'fee': 1300, 'due_on': '2027-01-10', 'fee_state': 'paid'};
    expect(feeLine(s, now: now), startsWith('Fee paid until'));
    expect(feeLine({...s, 'fee_state': 'overdue', 'due_on': '2026-12-10'}, now: now), startsWith('Fee ₹1,300 overdue since'));
    expect(classState({...s, 'fee_state': 'due'}), 'Fee due');
    expect(classState({...s, 'state': 'left'}), 'Left');
    expect(classState(s), 'In the batch');
    expect(feeLine({...s, 'fee_state': 'first', 'due_on': '2026-12-25'}, now: now), 'First fee ₹1,300 due today');
  });

  test('classes join Bookings: active ones by their next class, the rest in the past', () {
    final rows = classRows({
      'active': [
        {'id': 26, 'state': 'active', 'joined_on': '2026-11-10', 'next': batch['next']},
      ],
      'past': [
        {'id': 28, 'state': 'left', 'joined_on': '2026-12-01', 'next': null},
      ],
    });
    expect(rows.map((r) => [r['status'], r['start_time']]), [
      ['confirmed', '2026-12-28 17:00:00'],
      ['cancelled', '2026-12-01 00:00:00'],
    ]);
    expect(rows.every(isClassRow), isTrue);
    expect(isClassRow({'kind': 'visit'}), isFalse);
  });

  test('an Upcoming class leads with a fee that is owed, else the next class', () {
    final now = DateTime(2026, 12, 25, 10);
    final item = {
      'kind': 'class',
      'student_id': 26,
      'venue': 'Bright Minds Tuition',
      'batch': 'Class 10 Maths',
      'student': 'Arun',
      'start': '2026-12-26 17:00:00',
      'end': '2026-12-26 18:00:00',
      'fee': 1300,
      'due_on': '2027-01-10',
      'fee_state': 'paid',
    };
    final next = upcomingCard(item, now: now);
    expect(next.top, 'Tomorrow');
    expect(next.line, 'Class 10 Maths · Arun · 5–6 PM');
    expect(next.route, '/classes/26');
    final overdue = upcomingCard({...item, 'fee_state': 'overdue', 'due_on': '2026-12-10'}, now: now);
    expect(overdue.top, 'Fee overdue');
    expect(overdue.line, 'Class 10 Maths · Arun · ₹1,300 at the class');
    expect(overdue.urgent, isTrue);
    expect(upcomingCard({...item, 'fee_state': 'due', 'due_on': '2026-12-25'}, now: now).top, 'Fee due today');
  });
}
