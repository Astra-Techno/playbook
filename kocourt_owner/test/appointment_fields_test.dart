import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/appointment_fields.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';

void main() {
  test('appointment kinds: salons, garages and health care', () {
    expect(isAppointmentBusiness('salon'), isTrue);
    expect(isAppointmentBusiness('car_service'), isTrue);
    expect(isAppointmentBusiness('dentist'), isTrue);
    expect(isAppointmentBusiness('caterer'), isFalse);
    final setup = {
      'categories': [
        {'key': 'salon', 'model': 'appointment', 'bookable': true},
        {'key': 'dentist', 'model': 'appointment', 'bookable': false},
        {'key': 'hall', 'model': 'session', 'bookable': true},
      ],
    };
    expect(appointmentCategories(setup).map((c) => c['key']), ['salon']);
    expect(categoryOf(setup, 'salon')?['model'], 'appointment');
    expect(categoryOf(setup, 'dentist'), isNull);
  });

  test('setup: appointment fields ride on the setup body, booked straight away', () {
    final body = setupBody(
      category: 'salon',
      capacity: '',
      details: const {},
      fields: const [],
      advancePercent: '25',
      balanceDueDays: '7',
      balanceOnline: false,
      instantBooking: false,
      gstRegistered: false,
      gstin: '',
      appointment: appointmentSetupFields(atOnce: '2', openTime: '09:00', closeTime: '21:00', closedDays: {2, 0}),
    );
    expect(body['at_once'], 2);
    expect(body['open_time'], '09:00');
    expect(body['closed_days'], [0, 2]);
    expect(body['instant_booking'], isTrue);
    expect(
      missingSteps({
        'ready': ['at_once', 'menu'],
      }),
      ['Say how many customers you serve at once', 'Add at least one service to your menu'],
    );
  });

  test('a service on the menu: name, minutes in steps of 5, price', () {
    final ok = menuItemBody(name: '  Hair   cut ', minutes: '30', price: '1,500');
    expect(ok.body, {'name': 'Hair cut', 'minutes': 30, 'price': 1500, 'active': true});
    expect(menuItemBody(name: 'Check', minutes: '45', price: '0', active: false).body?['active'], isFalse);
    expect(menuItemBody(name: 'C', minutes: '30', price: '1').error, 'Name the service');
    expect(menuItemBody(name: 'Cut', minutes: '7', price: '1').error, startsWith('Say how long'));
    expect(menuItemBody(name: 'Cut', minutes: '485', price: '1').error, startsWith('Say how long'));
    expect(menuItemBody(name: 'Cut', minutes: '30', price: '').error, startsWith('Enter the price'));
  });

  test('durations read plainly', () {
    expect(durationWord(15), '15 min');
    expect(durationWord(60), '1 h');
    expect(durationWord(90), '1 h 30 min');
    expect(durationWord('180'), '3 h');
  });

  test('suggestions for a kind start a menu', () {
    expect(menuSuggestions('salon').first, ('Haircut', 30, 150));
    expect(menuSuggestions('car_service').map((s) => s.$1), contains('General service'));
    expect(menuSuggestions('dentist').map((s) => s.$1), contains('Check-up'));
    expect(menuSuggestions('caterer'), isEmpty);
    for (final k in appointmentKinds) {
      for (final s in menuSuggestions(k)) {
        expect(
          menuItemBody(name: s.$1, minutes: '${s.$2}', price: '${s.$3}').error,
          isNull,
          reason: '${s.$1} must be a valid service',
        );
      }
    }
  });

  test('a phone or walk-in booking: services, a time, a name', () {
    final r = phoneBookingBody(date: '2027-01-06', time: '10:30', serviceIds: [1, 2], name: ' Murugan ', phone: '98765 43210', note: ' Bike TN 67 ');
    expect(r.body, {
      'date': '2027-01-06',
      'time': '10:30',
      'service_ids': [1, 2],
      'customer_name': 'Murugan',
      'customer_phone': '9876543210',
      'note': 'Bike TN 67',
    });
    expect(phoneBookingBody(date: 'd', time: '10:30', serviceIds: [1], name: 'Selvi', phone: '', note: '').body?.containsKey('customer_phone'), isFalse);
    expect(phoneBookingBody(date: 'd', time: '10:30', serviceIds: [], name: 'A B', phone: '', note: '').error, 'Choose a service');
    expect(phoneBookingBody(date: 'd', time: null, serviceIds: [1], name: 'A B', phone: '', note: '').error, 'Choose a time');
    expect(phoneBookingBody(date: 'd', time: '10:30', serviceIds: [1], name: '', phone: '', note: '').error, "Enter the customer's name");
    expect(phoneBookingBody(date: 'd', time: '10:30', serviceIds: [1], name: 'Ravi', phone: '123', note: '').error, 'The mobile number has 10 digits');
  });

  test('marks: arrived and done from an hour before, no-show once started', () {
    final now = DateTime(2027, 1, 6, 10, 0);
    Map a(String start, {String? attendance, String status = 'confirmed'}) => {'start': start, 'attendance': attendance, 'status': status};
    expect(marksNow(a('2027-01-06 13:00:00'), now), isEmpty);
    expect(marksNow(a('2027-01-06 10:30:00'), now), ['arrived', 'done']);
    expect(marksNow(a('2027-01-06 09:45:00'), now), ['arrived', 'done', 'no_show']);
    expect(marksNow(a('2027-01-06 09:45:00', attendance: 'arrived'), now), ['done', 'no_show']);
    expect(marksNow(a('2027-01-06 09:45:00', attendance: 'done'), now), isEmpty);
    expect(marksNow(a('2027-01-06 09:45:00', status: 'cancelled'), now), isEmpty);
    expect(attendanceWord('no_show'), 'No-show');
  });

  test('free times and why a day has none', () {
    final reply = {
      'times': [
        {'time': '09:00', 'free': true},
        {'time': '09:15', 'free': false},
        {'time': '09:30', 'free': true},
      ],
      'closed': null,
    };
    expect(freeTimes(reply), ['09:00', '09:30']);
    expect(noTimesReason(reply), isNull);
    expect(noTimesReason({'times': [], 'closed': 'closed'}), 'You are closed on this day of the week.');
    expect(freeTimes(null), isEmpty);
    expect(timeGroups(['09:00', '11:45', '12:00', '16:45', '17:00']).map((g) => '${g.$1} ${g.$2.join(',')}'), [
      'Morning 09:00,11:45',
      'Afternoon 12:00,16:45',
      'Evening 17:00',
    ]);
    expect(timeGroups(['18:00']).map((g) => g.$1), ['Evening']);
  });

  test('a vehicle drop-off: marks, ready-by line and value', () {
    final a = {'dropoff': true, 'status': 'confirmed', 'start': '2027-01-06 09:30:00', 'ready_by': '2027-01-06 12:30:00', 'ready_set': false};
    final now = DateTime(2027, 1, 6, 9, 0);
    expect(marksNow(a, now), ['arrived', 'ready', 'done']);
    expect(marksNow({...a, 'attendance': 'arrived'}, now), ['ready', 'done']);
    expect(marksNow({...a, 'attendance': 'ready'}, now), ['done']);
    expect(marksNow({...a, 'attendance': 'arrived'}, DateTime(2027, 1, 6, 11)), ['ready', 'done']);
    expect(attendanceWord('arrived', dropOff: true), 'Dropped off');
    expect(attendanceWord('done', dropOff: true), 'Collected');
    expect(attendanceWord('arrived'), 'Arrived');
    expect(readyByLine(a), 'Ready by about 12:30 PM');
    expect(readyByLine({...a, 'ready_by': '2027-01-06 17:30:00', 'ready_set': true}), 'Ready by 5:30 PM');
    expect(readyByLine({...a, 'ready_by': '2027-01-07 11:00:00', 'ready_set': true}), 'Ready by Thu 7, 11 AM');
    expect(readyByValue('2027-01-06 09:30:00', 17, 30), '2027-01-06 17:30');
    expect(readyByValue('2027-01-06 09:30:00', 9, 0), '2027-01-07 09:00');
    expect(readyByValue('bad', 9, 0), '');
  });

  test('a clinic gives tokens: sessions checked, sorted, or turned off', () {
    expect(tokenKinds.contains('dentist') && !tokenKinds.contains('salon'), isTrue);
    expect(tokenSessionInputs(null), defaultTokenSessions);
    expect(tokenSessionInputs({'sessions': [{'name': 'Evening', 'start': '17:00', 'end': '21:00', 'limit': 40}]}).single.limit, '40');
    final ok = tokenSetupFields(on: true, minutes: '12', sessions: [
      (name: ' Evening ', start: '17:00', end: '21:00', limit: '40'),
      (name: 'Morning', start: '09:30', end: '13:00', limit: '30'),
    ]);
    expect(ok.error, isNull);
    expect(ok.body, {'minutes': 12, 'sessions': [
      {'name': 'Morning', 'start': '09:30', 'end': '13:00', 'limit': 30},
      {'name': 'Evening', 'start': '17:00', 'end': '21:00', 'limit': 40},
    ]});
    expect(tokenSetupFields(on: false, minutes: '', sessions: const []), (body: null, error: null));
    expect(tokenSetupFields(on: true, minutes: '2', sessions: defaultTokenSessions).error, 'Minutes per patient: 3 to 60');
    expect(tokenSetupFields(on: true, minutes: '10', sessions: [(name: 'Quick', start: '09:00', end: '09:15', limit: '5')]).error, 'Quick must be at least 30 minutes long');
    expect(tokenSetupFields(on: true, minutes: '10', sessions: [(name: 'A1', start: '09:00', end: '13:00', limit: '5'), (name: 'B1', start: '12:00', end: '15:00', limit: '5')]).error, 'Sessions must not overlap');
    expect(queueLine({'serving': 0, 'taken': 12, 'next_token': 13}), 'Not started · 12 tokens');
    expect(queueLine({'serving': 7, 'taken': 12, 'next_token': 14}), 'Now serving 7 · 13 given');
  });

  test('the people customers can pick, and a gap between customers', () {
    expect(gapChoices, [0, 5, 10, 15]);
    expect(peopleInputs([{'id': 3, 'name': 'Ravi'}]).single, (id: 3, name: 'Ravi'));
    final ok = peopleFields([(id: 3, name: ' Ravi '), (id: null, name: 'Selvi  K'), (id: null, name: '')]);
    expect(ok.error, isNull);
    expect(ok.body, [{'id': 3, 'name': 'Ravi'}, {'name': 'Selvi K'}]);
    expect(peopleFields([(id: null, name: 'Ravi'), (id: null, name: 'ravi')]).error, 'ravi is listed twice');
    expect(peopleFields([(id: null, name: 'R')]).error, 'Give each person a name (2 to 40 letters)');
    expect(withPerson({'person': {'id': 3, 'name': 'Ravi'}}), 'with Ravi');
    expect(withPerson({}), isNull);
  });

  test('a service can say how to get ready, and how late it can start', () {
    final r = menuItemBody(name: 'Fasting sugar', minutes: '15', price: '100', prep: ' 12 hours  fasting ', latestStart: '10:30');
    expect(r.body!['prep'], '12 hours fasting');
    expect(r.body!['latest_start'], '10:30');
    final any = menuItemBody(name: 'Thyroid', minutes: '15', price: '300', prep: '');
    expect(any.body!['latest_start'], '');
    final job = menuItemBody(name: 'AC service', minutes: '60', price: '500');
    expect(job.body!.containsKey('prep'), isFalse);
    expect(job.body!.containsKey('latest_start'), isFalse);
    expect(menuItemBody(name: 'X ray', minutes: '15', price: '1', prep: 'a' * 201).error, 'Keep the preparation note under 200 letters');
  });
}
