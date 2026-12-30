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

  test('gym plans, freezing and trials', () {
    final b = {
      'fee': 1200,
      'plans': [
        {'months': 3, 'fee': 3300, 'per_month': 1100},
      ],
      'trial': {'fee': 100},
      'trial_days': ['2027-01-20', '2027-01-22'],
    };
    expect(plansOf(b).single['months'], 3);
    expect(planLine(plansOf(b).single), '3 months ₹3,300 (₹1,100 a month)');
    expect(planFeeLine(plansOf(b).single), 'Pay ₹3,300 at the class, for 3 months.');
    expect(trialLine(b), 'Trial ₹100');
    expect(trialLine({'trial': {'fee': 0}}), 'Free trial');
    expect(trialLine({'trial': null}), '');
    expect(trialDays(b), [DateTime(2027, 1, 20), DateTime(2027, 1, 22)]);
    expect(trialBody(day: DateTime(2027, 1, 22), name: ' Mala  K ').body, {'date': '2027-01-22', 'name': 'Mala K'});
    expect(trialBody(day: null, name: 'Mala').error, isNotNull);
    expect(joinBody(student: 'Ravi', age: '', plan: 3).body!['plan_months'], 3);
    expect(joinBody(student: 'Ravi', age: '').body!.containsKey('plan_months'), isFalse);
    expect(payFee({'plan_months': 3, 'plan_fee': 3300, 'fee': 1200}), 3300);
    expect(payFee({'plan_months': 1, 'plan_fee': 1200, 'fee': 1200}), 1200);
    expect(frozenLine({'freeze': {'from': '2027-01-18', 'until': '2027-01-25', 'on': true}}), startsWith('Frozen until'));
    expect(frozenLine({'freeze': {'until': null}}), '');
    expect(freezeBody(from: DateTime(2027, 1, 20), days: 10, left: 15).body, {'from': '2027-01-20', 'days': 10});
    expect(freezeBody(from: DateTime(2027, 1, 20), days: 16, left: 15).error, 'Freeze for 1 to 15 days');
    final rows = classRows({
      'active': [],
      'past': [],
      'trials': [
        {'id': 5, 'name': 'Mala', 'batch': 'Morning', 'start': '2027-01-20 06:00:00', 'end': '2027-01-20 07:00:00', 'fee': 0},
      ],
    });
    expect(rows.single['class']['trial'], true);
    expect(rows.single['start_time'], '2027-01-20 06:00:00');
    expect(isClassRow(rows.single), isTrue);
  });

  test('a course of set classes', () {
    final b = {'fee': 4500, 'course': {'sessions': 15, 'note': 'LLR included'}};
    expect(batchFee(b), '₹4,500 for 15 classes');
    expect(batchFee({'fee': 1300}), '₹1,300 a month');
    expect(courseNote(b), 'LLR included');
    expect(joinFeeLine(b), 'Pay ₹4,500 at the class, once, for 15 classes.');
    expect(courseProgress({'state': 'active', 'course': {'sessions': 15, 'done': 4, 'left': 11}}), '4 of 15 classes done · 11 left');
    expect(courseProgress({'state': 'finished', 'course': {'sessions': 15, 'done': 15, 'left': 0}}), 'Finished: all 15 classes');
    expect(classState({'state': 'finished'}), 'Finished');
  });
}

