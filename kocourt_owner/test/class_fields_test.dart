import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/class_fields.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';

void main() {
  ({Map<String, dynamic>? body, String? error}) batch({
    String name = 'Class 10 Maths',
    Set<int> days = const {1, 3, 5},
    String? start = '17:00',
    String? end = '18:00',
    String seats = '15',
    String fee = '1,300',
  }) => batchBody(name: name, forWhom: ' State board ', weekdays: {...days}, start: start, end: end, seats: seats, fee: fee, mode: 'place');

  test('a batch body carries the days in order, the fee in rupees and its status', () {
    final r = batchBody(
      name: '  Class 10   Maths ',
      forWhom: ' State board ',
      weekdays: {5, 1, 3},
      start: '17:00',
      end: '18:00',
      seats: '15',
      fee: '1,300',
      mode: 'online',
      startsOn: '2027-01-04',
      open: false,
    );
    expect(r.error, isNull);
    expect(r.body, {
      'name': 'Class 10 Maths',
      'for_whom': 'State board',
      'weekdays': [1, 3, 5],
      'start_time': '17:00',
      'end_time': '18:00',
      'seats': 15,
      'fee': 1300,
      'mode': 'online',
      'starts_on': '2027-01-04',
      'status': 'closed',
    });
  });

  test('a batch body names the first thing wrong', () {
    expect(batch(name: 'A').error, contains('Name the batch'));
    expect(batch(days: {}).error, 'Choose the days the batch meets');
    expect(batch(start: null).error, 'Give the start and end time');
    expect(batch(end: '17:10').error, 'The class must end after it starts');
    expect(batch(end: '23:30').error, 'A class can be up to 6 hours');
    expect(batch(seats: '0').error, 'Seats: 1 to 200');
    expect(batch(fee: 'free').error, contains('monthly fee'));
    expect(batch(fee: '0').error, isNull);
  });

  test('a student body keeps the digits of the number and leaves out an empty age', () {
    final r = studentBody(student: ' Anu  R ', age: '', parent: ' Lakshmi ', phone: '98765 43210', firstMonthPaid: true);
    expect(r.body, {'student_name': 'Anu R', 'student_age': null, 'parent_name': 'Lakshmi', 'phone': '9876543210', 'first_month_paid': true});
    expect(studentBody(student: 'A', age: '', parent: '', phone: '', firstMonthPaid: false).error, "Enter the student's name");
    expect(studentBody(student: 'Anu', age: '1', parent: '', phone: '', firstMonthPaid: false).error, 'Age: 2 to 99, or leave it out');
    expect(studentBody(student: 'Anu', age: '9', parent: '', phone: '98765', firstMonthPaid: false).error, 'The mobile number has 10 digits');
  });

  test('class kinds come from the setup reply and set up like other kinds', () {
    final setup = {
      'categories': [
        {'key': 'tuition', 'model': 'class', 'bookable': true},
        {'key': 'yoga', 'model': 'class', 'bookable': false},
        {'key': 'salon', 'model': 'appointment', 'bookable': true},
      ],
      'ready': ['batches'],
    };
    expect(classCategories(setup).map((c) => c['key']), ['tuition']);
    expect(categoryOf(setup, 'tuition')?['model'], 'class');
    expect(missingSteps(setup), ['Add at least one batch, with its days, time, seats and fee']);
    expect(isClassBusiness('silambam'), isTrue);
    expect(isClassBusiness('salon'), isFalse);
  });

  test('fee words, seats and days from a reply', () {
    expect(feeWord('overdue'), 'Fee overdue');
    expect(feeWord(null), '');
    expect(seatsLine({'seats': 15, 'taken': 12}), '12 of 15 seats taken');
    expect(seatsLine({'seats': 2, 'taken': 2}), 'Full');
    expect(weekdaysOf({'weekdays': [2, 4, 6]}), {2, 4, 6});
    expect(rowsOf({'batches': [{'id': 1}, 'x']}, 'batches'), [{'id': 1}]);
  });

  test('gym plans, freezing and a trial', () {
    final r = batchPlanFields(prices: {3: '3300', 6: '', 12: '11,000'}, freezeDays: '15', trialOn: true, trialFee: '');
    expect(r.body, {
      'plans': [
        {'months': 3, 'fee': 3300},
        {'months': 12, 'fee': 11000},
      ],
      'freeze_days': 15,
      'trial': {'fee': 0},
    });
    expect(batchPlanFields(prices: {}, freezeDays: '', trialOn: false, trialFee: 'x').body, {'plans': <Map>[], 'freeze_days': 0, 'trial': null});
    expect(batchPlanFields(prices: {6: '0'}, freezeDays: '0', trialOn: false, trialFee: '').error, 'Give the price for 6 months in rupees');
    expect(batchPlanFields(prices: {}, freezeDays: '120', trialOn: false, trialFee: '').error, 'Freeze: 0 to 90 days');
    expect(batchPlanFields(prices: {}, freezeDays: '', trialOn: true, trialFee: '5000').error, 'The trial costs ₹0 to ₹2000');
    final b = {
      'plans': [
        {'months': 3, 'fee': 3300},
      ],
      'trial': {'fee': 100},
    };
    expect(planPricesOf(b), {3: '3300'});
    String same(String s) => s;
    String money(Object? v) => '₹$v';
    expect(plansLine(b, same, money), '3 months ₹3300');
    expect(trialLine(b, same, money), 'Trial ₹100');
    expect(trialLine({'trial': {'fee': 0}}, same, money), 'Free trial');
    expect(trialLine({'trial': null}, same, money), '');
    expect(freezeBody(from: '2027-01-20', days: '10', left: 15).body, {'from': '2027-01-20', 'days': 10});
    expect(freezeBody(from: '2027-01-20', days: '16', left: 15).error, 'Freeze for 1 to 15 days');
  });

  test('a course of set classes', () {
    String t(String x) => x;
    expect(courseFields(on: false, sessions: '', note: '').body, {'course': null});
    final c = courseFields(on: true, sessions: '15', note: ' LLR  included ');
    expect(c.body!['course'], {'sessions': 15, 'note': 'LLR included'});
    expect(c.body!['plans'], isEmpty);
    expect(courseFields(on: true, sessions: '0', note: '').error, 'A course has 1 to 100 classes');
    expect(courseLine({'course': {'sessions': 15, 'note': 'LLR included'}}, t), '15 classes · LLR included');
    expect(courseLine({'course': null}, t), '');
    expect(courseProgress({'state': 'active', 'course': {'sessions': 15, 'done': 4}}, t), '4 of 15 classes done');
    expect(courseProgress({'state': 'finished', 'course': {'sessions': 15, 'done': 15}}, t), 'Finished: all 15 classes');
  });
}
