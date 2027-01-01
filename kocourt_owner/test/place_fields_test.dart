import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/owner_tamil.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';
import 'package:kocourt_owner/screens/owner/licence_fields.dart';
import 'package:kocourt_owner/screens/owner/appointment_fields.dart';
import 'package:kocourt_owner/screens/owner/visit_fields.dart';
import 'package:kocourt_owner/screens/owner/class_fields.dart';

void main() {
  test('site visit: what was asked, the times and the days before the work', () {
    expect(siteVisit({'site_visit': null}), isNull);
    final v = siteVisit({'site_visit': {'wanted_on': '2027-01-04', 'window': 'evening', 'at': null}})!;
    expect((v.wanted, v.at, v.window), ('2027-01-04', null, 'evening'));
    expect(siteVisit({'site_visit': {'at': '2027-01-04 10:30:00'}})!.at, DateTime(2027, 1, 4, 10, 30));
    expect(visitTimes().first, '07:00');
    expect(visitTimes().last, '21:00');
    expect(visitTimes(), hasLength(29));
    expect(visitStart('evening'), '16:00');
    expect(visitStart(''), '09:00');
    final days = visitDays({'sessions': [{'date': '2027-01-05', 'name': '9 AM'}]}, DateTime(2027, 1, 1, 18));
    expect(days.first, DateTime(2027, 1, 1));
    expect(days.last, DateTime(2027, 1, 5));
  });

  test('a quote can hold for 7 or 14 days and ask a token', () {
    expect(quoteBody(price: '80000', note: '', hours: 336, token: '2000').body, {'price': 80000, 'note': '', 'valid_hours': 336, 'token': 2000});
    expect(quoteBody(price: '80000', note: '', hours: 168).body!.containsKey('token'), isFalse);
    expect(quoteBody(price: '80000', note: '', hours: 100).error, isNotNull);
    expect(quoteBody(price: '80000', note: '', hours: 48, token: '400').error, 'The token: at least ₹500, or leave it out');
    expect(quoteBody(price: '1000', note: '', hours: 48, token: '1000').error, 'The token must be less than the price');
  });

  final setup = {
    'category': 'sports',
    'categories': [
      {'key': 'sports', 'model': 'slot', 'details': []},
      {
        'key': 'hall',
        'model': 'session',
        'label': 'Marriage & party hall',
        'details': [
          {'key': 'ac', 'type': 'enum', 'options': ['none', 'full']},
          {'key': 'rooms', 'type': 'number'},
          {'key': 'veg_only', 'type': 'bool'},
        ],
      },
      {'key': 'farmhouse', 'model': 'session', 'details': []},
    ],
    'ready': ['kind', 'profile', 'sessions'],
  };

  test('only kinds booked by the session are offered', () {
    expect(sessionCategories(setup).map((c) => c['key']), ['hall', 'farmhouse']);
    expect(isSessionPlace('hall'), isTrue);
    expect(isSessionPlace('sports'), isFalse);
    expect(isSessionPlace(null), isFalse);
    expect(detailFields(categoryOf(setup, 'hall')).map((f) => f['key']), ['ac', 'rooms', 'veg_only']);
    expect(categoryOf(setup, 'sports'), isNull);
  });

  test('what is missing reads as steps', () {
    expect(missingSteps(setup), hasLength(3));
    expect(missingSteps({'ready': []}), isEmpty);
  });

  test('the setup body keeps only filled-in details of this kind, as the right types', () {
    final body = setupBody(
      category: 'hall',
      capacity: ' 500 ',
      details: {'ac': 'full', 'rooms': '4', 'veg_only': true, 'pool': true, 'empty': ''},
      fields: detailFields(categoryOf(setup, 'hall')),
      advancePercent: '25',
      balanceDueDays: '7',
      balanceOnline: false,
      instantBooking: false,
      gstRegistered: true,
      gstin: ' 33aaaaa0000a1z9 ',
    );
    expect(body['capacity'], 500);
    expect(body['details'], {'ac': 'full', 'rooms': 4, 'veg_only': true});
    expect(body['advance_percent'], 25);
    expect(body['gstin'], '33AAAAA0000A1Z9');
    expect(body['instant_booking'], isFalse);
  });

  test('services priced per job are offered beside places, and set up without sessions', () {
    final both = {
      'categories': [
        {'key': 'hall', 'model': 'session', 'details': []},
        {'key': 'caterer', 'model': 'quote', 'capacity_label': 'Guests served', 'details': [{'key': 'food', 'type': 'enum', 'options': ['veg', 'non_veg']}]},
        {'key': 'sports', 'model': 'slot', 'details': []},
      ],
    };
    expect(sessionCategories(both).map((c) => c['key']), ['hall']);
    expect(serviceCategories(both).map((c) => c['key']), ['caterer']);
    expect(categoryOf(both, 'caterer')?['capacity_label'], 'Guests served');
    expect(categoryOf(both, 'sports'), isNull);
    expect(isServiceBusiness('caterer') && isServiceBusiness('nadaswaram'), isTrue);
    expect(isServiceBusiness('hall') || isServiceBusiness('salon') || isServiceBusiness(null), isFalse);
    expect(isEnquiryBusiness('hall') && isEnquiryBusiness('photographer'), isTrue);
    expect(isEnquiryBusiness('sports'), isFalse);
    expect(missingSteps({'ready': ['events_at_once']}), ['Say how many events you can cover at the same time']);

    Map<String, dynamic> body({bool service = true, String at = '2', String from = '', String km = ' 60 '}) => setupBody(
      category: 'caterer',
      capacity: '1500',
      details: {'food': 'veg'},
      fields: detailFields(categoryOf(both, 'caterer')),
      advancePercent: '25',
      balanceDueDays: '7',
      balanceOnline: true,
      instantBooking: true,
      gstRegistered: false,
      gstin: '',
      service: service,
      eventsAtOnce: at,
      priceFrom: from,
      areaKm: km,
    );
    final b = body(from: '2,50');
    expect(b['events_at_once'], 2);
    expect(b['price_from'], 250);
    expect(b['area_km'], 60);
    expect(b['instant_booking'], isFalse, reason: 'a service always quotes first');
    final blank = body(from: '', km: '');
    expect(blank.containsKey('price_from') && blank['price_from'] == null, isTrue, reason: 'blank clears the price');
    expect(blank['area_km'], isNull);
    final hall = body(service: false);
    expect(hall.containsKey('events_at_once'), isFalse);
    expect(hall['instant_booking'], isTrue);
  });

  test('a service day reads as free, with room, full, blocked or past', () {
    expect(serviceDayState(null), 'none');
    expect(serviceDayState({'status': 'free', 'left': 2, 'events': [], 'quotes': []}), 'free');
    expect(serviceDayState({'status': 'free', 'left': 1, 'events': [{}], 'quotes': []}), 'some');
    expect(serviceDayState({'status': 'free', 'left': 1, 'events': [], 'quotes': [{}]}), 'some');
    expect(serviceDayState({'status': 'booked', 'left': 0}), 'full');
    expect(serviceDayState({'status': 'held', 'left': 0}), 'full');
    expect(serviceDayState({'status': 'blocked'}), 'blocked');
    expect(serviceDayState({'status': 'past'}), 'past');
    expect(serviceDayWord('some'), 'Room for more');
    expect(eventHours('2027-02-14 06:00:00', '2027-02-14 14:00:00'), '6 AM – 2 PM');
    expect(eventHours('2027-02-14 17:00:00', '2027-02-15 01:30:00'), '5 PM – 1:30 AM (next day)');
    expect(eventHours(null, '2027-02-14 14:00:00'), '');
  });

  test('times typed loosely become HH:MM, and overnight sessions are spotted', () {
    expect(cleanClock('6'), '06:00');
    expect(cleanClock('16:30'), '16:30');
    expect(cleanClock(' 06:05 '), '06:05');
    expect(cleanClock('24:00'), isNull);
    expect(cleanClock('6 PM'), isNull);
    expect(endsNextDay('16:00', '01:00'), isTrue);
    expect(endsNextDay('12:00', '12:00'), isTrue);
    expect(endsNextDay('06:00', '15:00'), isFalse);
    expect(sessionHours({'start_time': '16:00', 'end_time': '01:00', 'ends_next_day': true}), '4 PM – 1 AM (next day)');
    expect(sessionHours({'start_time': '06:30', 'end_time': '15:00', 'ends_next_day': false}), '6:30 AM – 3 PM');
    expect(sessionHours(weddingPackage()), '3 PM (day before) – 2 PM');
    expect(startsDayBefore(weddingPackage()), isTrue);
    expect(weddingHallKinds.contains('hall') && !weddingHallKinds.contains('studio'), isTrue);
    expect(hour12('16:30:00'), '4:30 PM');
  });

  test('rupees use Indian grouping', () {
    expect(inr(500), '₹500');
    expect(inr(45000), '₹45,000');
    expect(inr(125000), '₹1,25,000');
    expect(inr(10000000), '₹1,00,00,000');
    expect(inr('40000.00'), '₹40,000');
  });

  test('rates in words', () {
    expect(rateWords({'price': 60000}), '₹60,000');
    expect(rateWords({'percent': -20}), '20% off');
    expect(rateWords({'percent': 12.5}), '12.5% more');
    expect(rateTemplate({'percent': -20}).$1, '{0}% off');
    expect(rateTemplate({'percent': -20}).$2, ['20']);
  });

  test('the month grid starts on Monday and pads both ends', () {
    final weeks = monthWeeks('2027-02'); // 1 Feb 2027 is a Monday
    expect(weeks.first.first, '2027-02-01');
    expect(weeks, hasLength(4));
    final march = monthWeeks('2027-03'); // 1 Mar 2027 is a Monday too; 31 days
    expect(march.last.where((d) => d != null), ['2027-03-29', '2027-03-30', '2027-03-31']);
    final may = monthWeeks('2027-05'); // starts on a Saturday
    expect(may.first.take(5).every((d) => d == null), isTrue);
    expect(may.first[5], '2027-05-01');
    expect(shiftMonth('2027-12', 1), '2028-01');
    expect(shiftMonth('2027-01', -1), '2026-12');
    expect(mondayFirst(['S', 'M', 'T', 'W', 'T', 'F', 'S']), ['M', 'T', 'W', 'T', 'F', 'S', 'S']);
  });

  test('a day reads as free, partly taken, full or past', () {
    Map<String, dynamic> day(List<String> s) => {'sessions': [for (final x in s) {'status': x}]};
    expect(dayState(day(['free', 'free'])), 'free');
    expect(dayState(day(['booked', 'free'])), 'some');
    expect(dayState(day(['booked', 'held'])), 'full');
    expect(dayState(day(['past', 'past'])), 'past');
    expect(dayState(null), 'none');
    expect(daysByDate({'days': [{'date': '2027-02-14', 'sessions': []}]}).keys, ['2027-02-14']);
  });

  test('a diary entry is checked before it is sent', () {
    ({Map<String, dynamic>? body, String? error}) entry({List<int> ids = const [3], String total = '85000', String advance = '', String? method}) => diaryBody(
          date: '2027-02-14',
          sessionIds: ids,
          spaceId: null,
          name: 'Lakshmi',
          phone: '98765 43210',
          event: 'Wedding',
          guests: '500',
          total: total,
          advance: advance,
          method: method,
          notes: '',
        );
    expect(entry(ids: []).error, 'Choose the sessions booked');
    expect(entry(total: '').error, isNotNull);
    expect(entry(advance: '90000').error, 'The advance cannot be more than the total');
    expect(entry(advance: '20000').error, 'Say how the advance was paid: cash or UPI');
    final ok = entry(advance: '20000', method: 'cash');
    expect(ok.error, isNull);
    expect(ok.body!['customer_phone'], '9876543210');
    expect(ok.body!['guests'], 500);
    expect(ok.body!['method'], 'cash');
    expect(ok.body!.containsKey('sub_court_id'), isFalse);
    expect(entry().body!.containsKey('method'), isFalse);
  });

  test('going back to hourly bookings sends only the sports kind', () {
    expect(hourlyAgainBody, {'category': 'sports'});
    expect(isSessionPlace(hourlyAgainBody['category']), isFalse);
  });

  test('every line on the hall, farm house and studio screens has Tamil', () {
    final keys = <String>{};
    for (final f in [
      'lib/screens/owner/place_setup_screen.dart',
      'lib/screens/owner/place_month_screen.dart',
      'lib/screens/owner/place_enquiries_screen.dart',
      'lib/screens/owner/place_balances_screen.dart',
      'lib/screens/owner/service_month_screen.dart',
      'lib/screens/owner/appointment_screens.dart',
      'lib/screens/owner/visit_screens.dart',
      'lib/screens/owner/class_screens.dart',
      'lib/screens/owner/licence_screen.dart',
      'lib/screens/owner/venue_detail_screen.dart',
    ]) {
      final src = File(f).readAsStringSync();
      for (final m in RegExp(r"\bot[f]?\(\s*'((?:[^'\\]|\\.)*)'").allMatches(src)) {
        if (!m.group(1)!.contains(r'$')) keys.add(m.group(1)!);
      }
      for (final m in RegExp(r'\bot[f]?\(\s*"([^"\\]*)"').allMatches(src)) {
        if (!m.group(1)!.contains(r'$')) keys.add(m.group(1)!);
      }
    }
    for (final s in ['free', 'booked', 'held', 'blocked', 'past']) {
      keys.add(statusWord(s));
    }
    for (final s in ['free', 'some', 'full', 'past']) {
      keys.add(dayWord(s));
    }
    for (final o in ['none', 'partial', 'full', 'optional', 'mandatory', 'allowed', 'in_house', 'not_allowed', 'veg', 'non_veg', 'both']) {
      keys.add(optionWord(o));
    }
    keys.addAll(missingSteps({'ready': ['kind', 'profile', 'sessions', 'events_at_once', 'at_once', 'menu', 'per_window', 'location', 'batches']}));
    for (final e in _appointmentMessages()) {
      keys.add(e);
    }
    keys.addAll(_visitMessages());
    keys.addAll(_classMessages());
    keys.addAll(_licenceMessages());
    for (final s in ['free', 'some', 'full', 'blocked', 'past']) {
      keys.add(serviceDayWord(s));
    }
    for (final s in ['new', 'quoted', 'booked', 'declined', 'expired', 'withdrawn']) {
      keys.add(enquiryStatusWord(s));
    }
    final now = DateTime(2027, 2, 10);
    for (final d in [null, '2027-02-10', '2027-02-11', '2027-02-09', '2027-02-05', '2027-02-20']) {
      keys.add(dueTemplate(d, now).$1);
    }
    for (final (price, note, hours) in [('', '', 48), ('5', 'x' * 301, 48), ('5', '', 12)]) {
      keys.add(quoteBody(price: price, note: note, hours: hours).error!);
    }
    for (final e in _jobErrors()) {
      keys.add(e);
    }
    keys.addAll(['Cash', 'UPI', 'the app']);
    // The labels of each service kind's own fields, as the server sends them.
    keys.addAll(['Guests served', 'Food', 'Smallest order (guests)', 'Banana leaf service', 'Candid photos', 'Drone shots', 'Saree draping']);
    final missing = [for (final k in keys) if (!ownerTamil.containsKey(k)) k];
    expect(missing, isEmpty);
  });

  test('enquiries: dates grouped, open states, quote body', () {
    final e = {
      'status': 'quoted',
      'sessions': [
        {'date': '2027-02-14', 'name': 'Morning'},
        {'date': '2027-02-14', 'name': 'Evening'},
        {'date': '2027-02-15', 'name': 'Morning'},
      ],
    };
    expect([for (final (d, n) in enquiryDates(e)) '$d ${n.join('+')}'], ['2027-02-14 Morning+Evening', '2027-02-15 Morning']);
    expect(enquiryOpen(e), isTrue);
    expect(enquiryOpen({'status': 'booked'}), isFalse);
    expect(enquiryRows({'enquiries': [e, 'x']}).length, 1);
    expect(enquiryRows(null), isEmpty);
    expect(quoteBody(price: '70,000', note: ' Food extra ', hours: 72).body, {'price': 70000, 'note': 'Food extra', 'valid_hours': 72});
    expect(quoteBody(price: '0', note: '', hours: 48).error, isNotNull);
    expect(enquiryStatusWord('quoted'), 'Quote sent');
  });

  test('balances: due lines by calendar day', () {
    final now = DateTime(2027, 2, 10, 23, 30);
    String due(String d) {
      final (t, v) = dueTemplate(d, now);
      return '$t $v';
    }

    expect(due('2027-02-10 06:00:00'), 'Due today []');
    expect(due('2027-02-11 00:00:00'), 'Due tomorrow []');
    expect(due('2027-02-13 00:00:00'), 'Due in {0} days [3]');
    expect(due('2027-02-09 00:00:00'), '1 day late []');
    expect(due('2027-02-06 00:00:00'), '{0} days late [4]');
    expect(dueTemplate(null, now).$1, 'No due date');
    expect(balanceRows({'balances': [{'amount': 5}]}).single['amount'], 5);
  });

  test('a service job taken by phone: dates sorted, venue required, money checked', () {
    ({Map<String, dynamic>? body, String? error}) job({List<JobDate>? dates, String venue = 'Lakshmi Mahal', String advance = '20000', String? method = 'cash'}) =>
        serviceDiaryBody(
          dates: dates ?? [(date: '2027-03-08', from: '06:00', to: '22:00'), (date: '2027-03-07', from: '06:00', to: '14:00')],
          name: 'Murugan',
          phone: '98765 43210',
          event: 'Wedding',
          guests: '800',
          venue: venue,
          total: '1,20,000',
          advance: advance,
          method: method,
          notes: ' Veg ',
        );
    final ok = job().body!;
    expect(ok['dates'], [
      {'date': '2027-03-07', 'from': '06:00', 'to': '14:00'},
      {'date': '2027-03-08', 'from': '06:00', 'to': '22:00'},
    ]);
    expect(ok['customer_phone'], '9876543210');
    expect(ok['total'], 120000);
    expect(ok['venue_text'], 'Lakshmi Mahal');
    expect(ok['notes'], 'Veg');
    expect(ok['method'], 'cash');
    expect(job(venue: ' ').error, 'Say where the event is: the hall or the address');
    expect(job(dates: []).error, 'Choose the dates');
    expect(job(dates: [(date: '2027-03-07', from: '14:00', to: '10:00')]).error, 'Each date must end after it starts');
    expect(job(dates: [(date: '2027-03-07', from: '18:00', to: '00:00')]).error, isNull);
    expect(job(advance: '200000').error, 'The advance cannot be more than the total');
    expect(job(method: null).error, 'Say how the advance was paid: cash or UPI');
    expect(job(advance: '', method: null).body!.containsKey('method'), isFalse);
  });
}

/// Every appointment message the business app can show, for the Tamil check.
List<String> _appointmentMessages() => [
  for (final (n, m, p) in [('', '30', '1'), ('Cut', '7', '1'), ('Cut', '30', '-1')]) menuItemBody(name: n, minutes: m, price: p).error!,
  for (final (t, ids, n, ph) in [('10:00', <int>[], 'A', ''), (null, [1], 'Ravi', ''), ('10:00', [1], '', ''), ('10:00', [1], 'Ravi', '123')])
    phoneBookingBody(date: '2027-01-06', time: t, serviceIds: ids, name: n, phone: ph, note: '').error!,
  for (final a in ['arrived', 'done', 'no_show']) attendanceWord(a),
  for (final c in ['closed', 'not_taking', 'too_late', 'too_long']) noTimesReason({'closed': c})!,
  ...weekdayNames,
  for (final k in appointmentKinds)
    for (final s in menuSuggestions(k)) s.$1,
  'Marked arrived.', 'Marked done.', 'Marked as a no-show.',
  for (final g in timeGroups(['09:00', '13:00', '18:00'])) g.$1,
];

/// Every visit message the business app can show, for the Tamil check.
List<String> _visitMessages() => [
  for (final (ids, w, a, n, ph) in [
    (<int>[], '09:00', '4, Market Road', 'A', ''),
    ([1], null, '4, Market Road', 'A', ''),
    ([1], '09:00', 'Home', 'A', ''),
    ([1], '09:00', 'x' * 201, 'A', ''),
    ([1], '09:00', '4, Market Road', '', ''),
    ([1], '09:00', '4, Market Road', 'Ravi', '1'),
  ])
    phoneVisitBody(date: '2027-01-04', window: w, serviceIds: ids, address: a, name: n, phone: ph, note: '').error!,
  for (final m in ['on_the_way', 'done', 'no_access']) visitMarkWord(m),
  for (final c in ['closed', 'not_taking', 'too_late']) noWindowsReason({'closed': c})!,
  for (final k in visitKinds)
    for (final s in visitMenuSuggestions(k)) s.$1,
  // The server's replies to a mark and a phone visit.
  'The customer is told you are on the way.', 'Marked: no one home.', 'Visit added.',
];

/// Every licence message the business app can show, for the Tamil check.
List<String> _licenceMessages() => [
  ...missingSteps({'ready': ['licence']}),
  ...missingSteps({'ready': ['licence'], 'licence': {'state': 'pending'}}),
  for (final st in ['none', 'pending', 'approved', 'expiring', 'expired', 'rejected']) ...[
    licenceTitle(st),
    licenceLine({'state': st, 'approved': {'valid_until': '2028-03-31'}}),
  ],
  licenceLine({'state': 'approved', 'approved': {'valid_until': null}}),
  for (final (n, h, b, u, e, p) in [
    ('', 'S. Murugan', 'Board', DateTime(2030), false, true),
    ('A#1', 'S. Murugan', 'Board', DateTime(2030), false, true),
    ('EC 1', 'S', 'Board', DateTime(2030), false, true),
    ('EC 1', 'S. Murugan', '', DateTime(2030), false, true),
    ('EC 1', 'S. Murugan', 'Board', null, false, true),
    ('EC 1', 'S. Murugan', 'Board', DateTime(2020), false, true),
    ('EC 1', 'S. Murugan', 'Board', null, true, false),
  ])
    licenceBody(number: n, holderName: h, issuedBy: b, validUntil: u, noEndDate: e, hasPhoto: p, today: DateTime(2027)).$2!,
  // What to send, as the server names it for each kind (LicenceCheck::DOCS).
  'Electrical contractor licence or wireman permit', 'Pest control operator licence (Insecticides Act)', "Doctor's registration",
  "Dentist's registration", 'Clinical establishment registration', 'Registration as a Siddha or Ayurveda doctor', "Physiotherapist's registration",
  'Sent. Reservd checks it within two working days.',
];

/// Every class message the business app can show, for the Tamil check.
List<String> _classMessages() {
  String? b({String name = 'Maths', Set<int> days = const {1}, String? start = '17:00', String end = '18:00', String seats = '5', String fee = '100'}) =>
      batchBody(name: name, forWhom: '', weekdays: {...days}, start: start, end: end, seats: seats, fee: fee, mode: 'place').error;
  String? s({String name = 'Anu', String age = '', String phone = ''}) =>
      studentBody(student: name, age: age, parent: '', phone: phone, firstMonthPaid: false).error;
  return [
    b(name: '')!, b(days: {})!, b(start: null)!, b(end: '17:00')!, b(end: '23:30')!, b(seats: '0')!, b(fee: 'x')!,
    s(name: '')!, s(age: '1')!, s(phone: '1')!,
    for (final f in ['paid', 'first', 'due', 'overdue']) feeWord(f),
    ...classDayNames.values,
    // The server's replies and refusals.
    'Batch added.', 'Batch saved.', 'Student added.', 'Marked paid.', 'Student removed.',
    'This batch is closed. Open it to add students.', 'This student has left the batch', 'This student just changed. Reload.',
    'Enter the name to call', 'Start within 6 months', 'The class is busy. Try again.',
  ];
}

/// Every message serviceDiaryBody can give, for the Tamil check.
List<String> _jobErrors() {
  String? e({List<JobDate>? dates, String name = 'Murugan', String event = 'Wedding', String venue = 'Hall', String total = '10', String advance = '', String? method}) =>
      serviceDiaryBody(dates: dates ?? [(date: '2027-03-07', from: '06:00', to: '22:00')], name: name, phone: '', event: event, guests: '', venue: venue,
          total: total, advance: advance, method: method, notes: '').error;
  return [
    e(dates: [])!,
    e(dates: List.generate(8, (i) => (date: '2027-03-0${i + 1}', from: '06:00', to: '22:00')))!,
    e(dates: [(date: '2027-03-07', from: '10:00', to: '09:00')])!,
    e(name: '')!,
    e(event: '')!,
    e(venue: '')!,
    e(total: 'x')!,
    e(advance: 'x')!,
    e(advance: '20')!,
    e(advance: '5')!,
  ];

}

