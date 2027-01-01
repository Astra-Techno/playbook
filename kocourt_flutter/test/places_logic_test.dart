import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/places/places_logic.dart';
import 'package:kocourt/screens/notifications/notification_groups.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  test('home work: a site visit before the quote', () {
    final dates = [ServiceDate('2027-01-10', from: '09:00', to: '18:00')];
    final r = serviceEnquiryBody(
      dates: dates,
      eventType: 'Paint a 2BHK house',
      guests: '',
      message: '',
      venueText: '12 Gandhi Road, Sivakasi',
      homeWork: true,
      siteVisit: (date: '2027-01-04', window: 'morning'),
    );
    expect(r.body!['site_visit'], {'date': '2027-01-04', 'window': 'morning'});
    expect(r.body!['venue_text'], '12 Gandhi Road, Sivakasi');
    final late = serviceEnquiryBody(dates: dates, eventType: 'Tiles', guests: '', message: '', venueText: 'Home, Sivakasi', siteVisit: (date: '2027-01-11', window: 'evening'));
    expect(late.error, 'The site visit must be before the work starts');
    expect(serviceEnquiryBody(dates: dates, eventType: 'Tiles', guests: '', message: '', homeWork: true).error, 'Enter the address of the site');
    expect(serviceEnquiryBody(dates: dates, eventType: 'Tiles', guests: '', message: '', venueText: 'Home, Sivakasi').body!.containsKey('site_visit'), isFalse);
    final days = siteVisitDays('2027-01-03', DateTime(2027, 1, 1, 20));
    expect(days, [DateTime(2027, 1, 1), DateTime(2027, 1, 2), DateTime(2027, 1, 3)]);
    expect(siteVisitDays('2027-03-01', DateTime(2027, 1, 1)), hasLength(15));
    expect(siteVisitLine({'site_visit': null}), isNull);
    expect(siteVisitLine({'site_visit': {'wanted_on': '2027-01-04', 'window': 'morning', 'at': null}}), contains('Waiting for a time'));
    expect(siteVisitLine({'site_visit': {'wanted_on': '2027-01-04', 'window': 'morning', 'at': '2027-01-04 10:30:00'}}), startsWith('Site visit: '));
  });

  test('card facts read like a sentence', () {
    expect(
      placeFacts({'capacity': 600, 'category': 'hall', 'details': {'ac': 'full', 'rooms': 8, 'veg_only': true}}),
      'Seats 600 · AC · 8 rooms · Veg only',
    );
    expect(placeFacts({'capacity': 40, 'category': 'farmhouse', 'details': {'pool': true, 'ac': true, 'rooms': 1}}), 'Up to 40 guests · AC · 1 room · Pool');
    expect(placeFacts({'capacity': null, 'details': {'ac': 'partial'}}), 'Part AC');
    expect(placeFacts({'details': null}), '');
    expect(fromPrice(40000), 'From ₹40,000 / session');
    expect(fromPrice(null), isNull);
    expect(fromPrice(0), isNull);
  });

  test('quick filters come from the details marked filter', () {
    final hall = {
      'details': [
        {'key': 'ac', 'type': 'enum', 'filter': true},
        {'key': 'rooms', 'type': 'number', 'filter': true},
        {'key': 'veg_only', 'type': 'bool', 'label': 'Vegetarian only', 'filter': true},
        {'key': 'parking_cars', 'type': 'number', 'filter': false},
      ],
    };
    expect(quickFilters(hall), [('Full AC', 'ac', 'full'), ('5+ rooms', 'rooms', '5'), ('Veg only', 'veg_only', '1')]);
    expect(quickFilters(null), isEmpty);
    expect(placesQuery(category: 'hall', date: DateTime(2027, 3, 5), guests: 300, filters: {'ac': 'full'}, lat: 9.4, lng: 77.8), {
      'category': 'hall',
      'date': '2027-03-05',
      'guests': 300,
      'ac': 'full',
      'lat': 9.4,
      'lng': 77.8,
    });
    expect(placesQuery(category: 'studio', guests: 0), {'category': 'studio'});
  });

  test('only session kinds are offered', () {
    final kinds = placeKinds({
      'categories': [
        {'key': 'sports', 'model': 'slot'},
        {'key': 'hall', 'model': 'session'},
        {'key': 'studio', 'model': 'session'},
      ],
    });
    expect(kinds.map((k) => k['key']), ['hall', 'studio']);
    expect(isSessionPlace('farmhouse'), isTrue);
    expect(isSessionPlace('sports'), isFalse);
    expect(isSessionPlace(null), isFalse);
  });

  test('month grid starts on Monday and day states', () {
    final weeks = monthWeeks(DateTime(2027, 3));
    expect(weeks.first.first, DateTime(2027, 3, 1)); // 1 Mar 2027 is a Monday
    expect(weeks.every((w) => w.length == 7), isTrue);
    expect(weeks.expand((w) => w).whereType<DateTime>().length, 31);
    Map day(List<String> s, [String? label]) => {
      'sessions': [for (final x in s) {'status': x, 'label': label}],
    };
    expect(dayState(day(['free', 'free'])), 'free');
    expect(dayState(day(['free', 'booked'])), 'some');
    expect(dayState(day(['held', 'booked'])), 'full');
    expect(dayState(day(['past', 'past'])), 'past');
    expect(dayState(null), 'none');
    expect(dayLabel(day(['free'], 'Muhurtham')), 'Muhurtham');
    expect(dayLabel(day(['free'])), isNull);
    expect(sessionWord('held'), 'Taken');
  });

  test('enquiry body', () {
    final picked = [
      {'session_id': 1, 'start': '2027-03-20 06:00:00', 'price': 40000},
      {'session_id': 2, 'start': '2027-03-20 16:00:00', 'price': 45000},
    ];
    expect(listedTotal(picked), 85000);
    final ok = enquiryBody(sessions: picked, eventType: ' Wedding ', guests: '450', message: ' Parking please ', spaceId: 3);
    expect(ok.error, isNull);
    expect(ok.body, {
      'sub_court_id': 3,
      'sessions': [
        {'date': '2027-03-20', 'session_id': 1},
        {'date': '2027-03-20', 'session_id': 2},
      ],
      'event_type': 'Wedding',
      'guests': 450,
      'message': 'Parking please',
    });
    final bare = enquiryBody(sessions: picked, eventType: 'Party', guests: '', message: '');
    expect(bare.body!.containsKey('guests'), isFalse);
    expect(bare.body!.containsKey('message'), isFalse);
    expect(bare.body!.containsKey('sub_court_id'), isFalse);
    expect(enquiryBody(sessions: const [], eventType: 'Party', guests: '', message: '').error, 'Choose at least one session');
    expect(enquiryBody(sessions: picked, eventType: 'x', guests: '', message: '').error, 'Say what the event is');
    expect(enquiryBody(sessions: picked, eventType: 'Party', guests: '0', message: '').error, 'Enter the number of guests');
  });

  test('my enquiries: words, paying a quote, lines', () {
    final now = DateTime(2026, 12, 25, 12);
    final quoted = {
      'status': 'quoted',
      'quote': {'price': 82000, 'expires_at': '2026-12-27 11:11:59'},
      'sessions': [
        {'date': '2027-03-20', 'name': 'Evening', 'start': '2027-03-20 16:00:00'},
        {'date': '2027-03-20', 'name': 'Morning', 'start': '2027-03-20 06:00:00'},
        {'date': '2027-03-21', 'name': 'Morning', 'start': '2027-03-21 06:00:00'},
      ],
    };
    expect(canPayQuote(quoted, now), isTrue);
    expect(canPayQuote(quoted, DateTime(2026, 12, 28)), isFalse);
    expect(canPayQuote({'status': 'new'}, now), isFalse);
    expect(firstStart(quoted), DateTime(2027, 3, 20, 6));
    expect(enquiryLines(quoted, now: now), ['Sat 20 Mar 2027 · Evening, Morning', 'Sun 21 Mar 2027 · Morning']);
    expect(enquiryWord('quoted'), 'Price ready');
    expect(enquiryWord('declined'), 'Not available');
    expect(enquiryOpen(quoted), isTrue);
    expect(myEnquiries({'enquiries': [quoted, 3]}).length, 1);
  });

  test('details and terms in words', () {
    final fields = [
      {'key': 'ac', 'label': 'Air conditioning', 'type': 'enum'},
      {'key': 'rooms', 'label': 'Rooms', 'type': 'number'},
      {'key': 'generator_backup', 'label': 'Generator backup', 'type': 'bool'},
      {'key': 'veg_only', 'label': 'Vegetarian only', 'type': 'bool'},
      {'key': 'own_catering', 'label': 'Hall catering', 'type': 'enum'},
    ];
    expect(detailLines({'ac': 'full', 'rooms': 8, 'generator_backup': true, 'veg_only': false, 'own_catering': 'none'}, fields), [
      'Fully air-conditioned',
      'Rooms: 8',
      'Generator backup',
    ]);
    // A business with no details once came as an empty list from the server.
    expect(detailLines(const [], fields), isEmpty);
    expect(termsLine({'advance_percent': 25, 'balance_due_days': 7}), '25% advance to book · balance 7 days before');
    expect(termsLine({'advance_percent': 100, 'balance_due_days': 7}), 'Pay in full to book');
    expect(termsLine({'advance_percent': 30, 'balance_due_days': 0}), '30% advance to book · balance on the day');
  });

  test('hall cancellation terms name dates', () {
    final policy = {
      'cancellation.enabled': true,
      'cancellation.full_hours': 1440,
      'cancellation.partial_hours': 720,
      'cancellation.partial_percent': 50,
      'cancellation.late_percent': 0,
      'refund.expected_days': 7,
    };
    final lines = PaymentService.dayTermLines(policy, DateTime(2027, 3, 20, 6));
    expect(lines.take(3), ['Cancel by Tue 19 Jan 2027: full refund', 'Cancel by Thu 18 Feb 2027: 50% refund', 'After that: no refund']);
    // On the ticket, later: deadlines already passed drop out.
    final start = DateTime(2027, 3, 20, 6);
    expect(PaymentService.dayTermLines(policy, start, now: DateTime(2027, 2, 1)).take(2), ['Cancel by Thu 18 Feb 2027: 50% refund', 'After that: no refund']);
    expect(PaymentService.dayTermLines(policy, start, now: DateTime(2027, 3, 1)).first, 'Cancel now: no refund');
    expect(PaymentService.dayTermLines({'cancellation.enabled': false}, DateTime(2027, 3, 20)).first, 'This place does not take cancellations in the app');
  });

  test('an enquiry notification opens My enquiries', () {
    expect(notificationRoute({'type': 'enquiry', 'court_id': 7}), '/enquiries');
  });

  test('a hall booking folds into one row', () {
    final rows = foldHallBookings([
      {'id': 30, 'type': 'day', 'booking_group': 'p26', 'start_time': '2027-05-15 06:00:00', 'end_time': '2027-05-15 15:00:00', 'total_price': '32941.17', 'status': 'confirmed'},
      {'id': 9, 'type': 'booking', 'start_time': '2027-01-02 07:00:00', 'end_time': '2027-01-02 08:00:00', 'total_price': '300', 'status': 'confirmed'},
      {'id': 31, 'type': 'day', 'booking_group': 'p26', 'start_time': '2027-05-15 16:00:00', 'end_time': '2027-05-16 01:00:00', 'total_price': '37058.83', 'status': 'confirmed'},
    ]);
    expect(rows.length, 2);
    final hall = rows.first;
    expect(isHallRow(hall), isTrue);
    expect(isHallRow(rows[1]), isFalse);
    expect(hall['hall_sessions'], 2);
    expect((hall['total_price'] as num).round(), 70000);
    expect(hall['start_time'], '2027-05-15 06:00:00');
    expect(hall['end_time'], '2027-05-16 01:00:00');
    final lone = foldHallBookings([
      {'id': 16, 'type': 'day', 'start_time': '2027-02-14 06:00:00', 'end_time': '2027-02-14 15:00:00', 'total_price': '60000', 'status': 'confirmed'},
    ]);
    expect(isHallRow(lone.single), isTrue);
  });

  test('ticket money, balance line and refund now', () {
    final now = DateTime(2027, 5, 1, 10);
    final order = {
      'status': 'confirmed',
      'balance_online': true,
      'sessions': [
        {'booking_id': 30, 'start': '2027-05-15 06:00:00', 'end': '2027-05-15 15:00:00', 'status': 'confirmed'},
        {'booking_id': 31, 'start': '2027-05-15 16:00:00', 'end': '2027-05-16 01:00:00', 'status': 'confirmed'},
      ],
      'installments': [
        {'id': 21, 'kind': 'advance', 'amount': 17500, 'status': 'paid'},
        {'id': 22, 'kind': 'balance', 'amount': 52500, 'due_at': '2027-05-08 06:00:00', 'status': 'due'},
      ],
    };
    expect(paidSoFar(order), 17500);
    expect(balanceLine(order, now), ('₹52,500 due by Sat 8 May', false));
    expect(balanceLine(order, DateTime(2027, 5, 10)), ('₹52,500 balance was due Sat 8 May', true));
    expect(canPayBalance(order), isTrue);
    expect(canPayBalance({...order, 'balance_online': false}), isFalse);
    expect(orderSessionLines(order, now: now), ['Sat 15 May · 6 AM–3 PM', 'Sat 15 May · 4 PM–1 AM (ends next day)']);
    expect(orderFirstStart(order), DateTime(2027, 5, 15, 6));
    final paid = {...order, 'installments': [
      {'kind': 'advance', 'amount': 17500, 'status': 'paid'},
      {'kind': 'balance', 'amount': 52500, 'status': 'paid'},
    ]};
    expect(balanceLine(paid, now), isNull);
    expect(paidSoFar(paid), 70000);
    final terms = {'cancellation.enabled': true, 'cancellation.full_hours': 1440, 'cancellation.partial_hours': 720, 'cancellation.partial_percent': 50, 'cancellation.late_percent': 0};
    final start = DateTime(2027, 5, 15, 6);
    expect(refundPercentNow(terms, start, DateTime(2027, 3, 1)), 100);
    expect(refundPercentNow(terms, start, DateTime(2027, 4, 1)), 50);
    expect(refundPercentNow(terms, start, now), 0);
    expect(refundPercentNow({'cancellation.enabled': false}, start, now), isNull);
  });

  test('balance and day-before notifications open the ticket', () {
    expect(notificationRoute({'type': 'balance', 'payment_id': '26'}), '/hall-booking/26');
    expect(notificationRoute({'type': 'balance'}), '/bookings');
    expect(bookedPaymentId({'payment_id': 27}), 27);
    expect(bookedPaymentId({'payment_id': null}), isNull);
    expect(bookedPaymentId({}), isNull);
  });

  test('services: kinds, price, distance and dates', () {
    final cats = {
      'categories': [
        {'key': 'hall', 'model': 'session'},
        {'key': 'caterer', 'model': 'quote', 'label': 'Caterers'},
        {'key': 'salon', 'model': 'appointment'},
      ],
    };
    expect(serviceKindsOf(cats).map((k) => k['key']), ['caterer']);
    expect(placeKinds(cats).map((k) => k['key']), ['hall']);
    expect(isServiceBusiness('caterer') && isServiceBusiness('photographer'), isTrue);
    expect(isServiceBusiness('hall') || isServiceBusiness('salon'), isFalse);
    expect(serviceFromPrice(250), 'From ₹250');
    expect(serviceFromPrice(0), isNull);
    expect(travelLine(60), 'Travels up to 60 km');
    expect(travelLine(null), isNull);
    expect(capacityLine(1500, 'Guests served'), 'Serves up to 1500 guests');
    expect(optionLine('food', 'non_veg'), 'Non-veg');
    expect(serviceDayState({'status': 'free', 'left': 2}), 'free');
    expect(serviceDayState({'status': 'free', 'left': 0}), 'full');
    expect(serviceDayState({'status': 'held', 'left': 0}), 'full');
    expect(serviceDayState({'status': 'blocked', 'left': 0}), 'full');
    expect(serviceDayState({'status': 'past'}), 'past');
    expect(serviceDayState(null), 'none');
    expect(hoursLine('06:00', '14:00'), '6 AM – 2 PM');
    expect(hoursLine('18:30', '01:00'), '6:30 PM – 1 AM (next day)');
    expect(ServiceDate('2027-02-14', from: '18:00', to: '01:00').nextDay, isTrue);
  });

  test('a service enquiry needs dates, the event and where it is', () {
    final dates = [ServiceDate('2027-02-15', from: '17:00', to: '23:00'), ServiceDate('2027-02-14')];
    final hall = serviceEnquiryBody(dates: dates, eventType: ' Wedding ', guests: '500', message: '', venueCourtId: 7, venueText: 'ignored');
    expect(hall.error, isNull);
    expect(hall.body, {
      'dates': [
        {'date': '2027-02-14', 'from': '06:00', 'to': '23:00'},
        {'date': '2027-02-15', 'from': '17:00', 'to': '23:00'},
      ],
      'event_type': 'Wedding',
      'guests': 500,
      'venue_court_id': 7,
    });
    final home = serviceEnquiryBody(dates: dates, eventType: 'Puja', guests: '', message: ' Veg only ', venueText: ' Our house, Sivakasi ');
    expect(home.body!['venue_text'], 'Our house, Sivakasi');
    expect(home.body!.containsKey('venue_court_id'), isFalse);
    expect(home.body!['message'], 'Veg only');
    expect(serviceEnquiryBody(dates: const [], eventType: 'Wedding', guests: '', message: '', venueCourtId: 7).error, 'Choose at least one date');
    expect(serviceEnquiryBody(dates: [for (var i = 1; i <= 8; i++) ServiceDate('2027-02-0$i')], eventType: 'Wedding', guests: '', message: '', venueCourtId: 7).error, 'Choose up to 7 dates');
    expect(serviceEnquiryBody(dates: dates, eventType: 'W', guests: '', message: '', venueCourtId: 7).error, 'Say what the event is');
    expect(serviceEnquiryBody(dates: dates, eventType: 'Wedding', guests: 'x', message: '', venueCourtId: 7).error, 'Enter the number of guests');
    expect(serviceEnquiryBody(dates: dates, eventType: 'Wedding', guests: '', message: '', venueText: 'ab').error, 'Say where the event is: your hall, or an address');
  });

  test('halls the family booked are offered as the venue', () {
    final halls = bookedHalls([
      {'status': 'booked', 'model': 'session', 'place_id': 7, 'place': 'Sri Murugan Mahal', 'sessions': [{'date': '2027-02-14'}]},
      {'status': 'booked', 'model': 'session', 'place_id': 7, 'place': 'Sri Murugan Mahal', 'sessions': [{'date': '2027-02-13'}]},
      {'status': 'quoted', 'model': 'session', 'place_id': 8, 'place': 'Green Acres', 'sessions': [{'date': '2027-03-01'}]},
      {'status': 'booked', 'model': 'quote', 'place_id': 9, 'place': 'Sri Lakshmi Caterers', 'sessions': [{'date': '2027-02-14'}]},
    ]);
    expect(halls, hasLength(1));
    expect(halls.first.placeId, 7);
    expect(halls.first.dates, ['2027-02-13', '2027-02-14']);
  });

  test('a wedding package is booked on the wedding date though it starts the day before', () {
    final pkg = {'date': '2027-03-21', 'session_id': 7, 'name': 'Wedding', 'start': '2027-03-20 15:00:00', 'end': '2027-03-21 14:00:00'};
    expect(sessionDate(pkg), '2027-03-21');
    expect(sessionTimes(pkg), '3 PM the day before – 2 PM');
    final body = enquiryBody(sessions: [pkg], eventType: 'Wedding', guests: '', message: '').body!;
    expect(body['sessions'], [{'date': '2027-03-21', 'session_id': 7}]);
    final evening = {'start': '2027-03-20 16:00:00', 'end': '2027-03-21 01:00:00'};
    expect(sessionDate(evening), '2027-03-20', reason: 'an older reply without a date uses the start');
    expect(sessionTimes(evening), '4 PM–1 AM (next day)');
    expect(sessionTimes({'date': '2027-03-20', 'start': '2027-03-20 06:00:00', 'end': '2027-03-20 15:00:00'}), '6 AM–3 PM');
  });

  test('My bookings says what the enquiries need: quotes to pay first', () {
    final now = DateTime(2027, 1, 10, 12);
    final quote = {'status': 'quoted', 'quote': {'expires_at': '2027-01-12 12:00:00'}};
    expect(enquiriesLine([quote, {'status': 'new'}, {'status': 'new'}], now), '1 quote to pay · 2 waiting for a reply');
    expect(enquiriesLine([quote, quote], now), '2 quotes to pay');
    expect(enquiriesLine([{'status': 'booked'}, {'status': 'declined'}], now), 'All answered', reason: 'nothing open');
  });

  test('a function plans its dates and meals from the main date', () {
    final wedding = functionPlan('Wedding', '2027-01-27');
    expect([for (final d in wedding) '${d.date} ${d.part} ${d.from}-${d.to}'], ['2027-01-26 Reception 17:00-23:00', '2027-01-27 Muhurtham 06:00-16:00']);
    // The reception day is taken: only the muhurtham day is planned.
    expect(functionPlan('Wedding', '2027-01-27', open: (d) => d != '2027-01-26').map((d) => d.date), ['2027-01-27']);
    expect(functionPlan('Birthday', '2027-03-05').single.toJson(), {'date': '2027-03-05', 'from': '17:00', 'to': '23:00'});
    expect(planNote(wedding), contains('Reception: Dinner'));
    expect(planNote(wedding), contains('Muhurtham: Breakfast + Lunch'));
  });

  test('meals turn on and off; the last one stays; other time keeps the hours', () {
    final d = ServiceDate('2027-01-27', meals: ['lunch']);
    d.toggleMeal('lunch');
    expect(d.meals, {'lunch'});
    d.toggleMeal('dinner');
    expect('${d.from}-${d.to}', '11:00-23:00');
    d.ownTime();
    expect(d.custom, isTrue);
    expect('${d.from}-${d.to}', '11:00-23:00');
    expect(ServiceDate('2027-01-28').meals, {'breakfast', 'lunch', 'dinner'});
    expect(ServiceDate('2027-01-28', from: '09:30', to: '13:00').custom, isTrue);
  });
}
