import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/places/places_logic.dart';
import 'package:kocourt/screens/notifications/notification_groups.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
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
    expect(PaymentService.dayTermLines({'cancellation.enabled': false}, DateTime(2027, 3, 20)).first, 'This place does not take cancellations in the app');
  });

  test('an enquiry notification opens My enquiries', () {
    expect(notificationRoute({'type': 'enquiry', 'court_id': 7}), '/enquiries');
  });
}
