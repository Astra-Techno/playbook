import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/sections_logic.dart';
import 'package:kocourt/screens/places/appointment_logic.dart';

void main() {
  final hours = {
    'open_time': '09:00',
    'close_time': '21:00',
    'closed_days': [2],
  };

  test('appointment kinds: salons, garages and health care', () {
    expect(isAppointmentBusiness('salon'), isTrue);
    expect(isAppointmentBusiness('tyres'), isTrue);
    expect(isAppointmentBusiness('dentist'), isTrue);
    final reply = {
      'categories': [
        {'key': 'salon', 'model': 'appointment', 'bookable': true},
        {'key': 'dentist', 'model': 'appointment', 'bookable': false},
        {'key': 'caterer', 'model': 'quote', 'bookable': true},
      ],
    };
    expect(appointmentKindsOf(reply).map((k) => k['key']), ['salon']);
    expect(appointmentTab('vehicle_wash'), 'Wash');
  });

  test('hours today read plainly', () {
    // 6 Jan 2027 is a Wednesday, 5 Jan a Tuesday.
    expect(hoursToday(hours, now: DateTime(2027, 1, 6, 8, 0)), 'Opens 9 AM today');
    expect(hoursToday(hours, now: DateTime(2027, 1, 6, 12, 0)), 'Open now · till 9 PM');
    expect(hoursToday(hours, now: DateTime(2027, 1, 6, 21, 0)), 'Closed for today');
    expect(hoursToday(hours, now: DateTime(2027, 1, 5, 12, 0)), 'Closed today · shut on Tuesdays');
    expect(hoursToday(null), '');
    expect(hoursLine(hours), '9 AM – 9 PM · shut on Tuesdays');
    expect(hoursLine({'open_time': '10:00', 'close_time': '19:30', 'closed_days': []}), '10 AM – 7:30 PM');
  });

  test('days to pick from skip the closed weekday, and start on an open day', () {
    final days = bookingDays({2}, now: DateTime(2027, 1, 4, 22, 0));
    expect(days.length, 14);
    expect(days.first.day, DateTime(2027, 1, 4));
    expect(days[1].closed, isTrue); // Tuesday
    expect(days.where((d) => d.closed).length, 2);
    expect(firstOpenDay({2}, now: DateTime(2027, 1, 5, 9)), DateTime(2027, 1, 6));
    expect(firstOpenDay(const {}, now: DateTime(2027, 1, 5, 9)), DateTime(2027, 1, 5));
  });

  test('menu, the chosen services and prices', () {
    final menu = menuOf({
      'menu': [
        {'id': 1, 'name': 'Haircut', 'minutes': 30, 'price': 150, 'active': true},
        {'id': 2, 'name': 'Shave', 'minutes': 15, 'price': 60, 'active': true},
        {'id': 5, 'name': 'Old', 'minutes': 15, 'price': 10, 'active': false},
      ],
    });
    expect(menu.map((m) => m['id']), [1, 2]);
    final p = picked(menu, [2, 1]);
    expect(p.items.map((m) => m['name']), ['Haircut', 'Shave']);
    expect(p.minutes, 45);
    expect(p.total, 210);
    expect(durationWord(45), '45 min');
    expect(durationWord(90), '1 h 30 min');
    expect(appointmentFromPrice(60), 'From ₹60');
    expect(appointmentFromPrice(null), isNull);
  });

  test('free times by part of day, and why a day has none', () {
    final reply = {
      'times': [
        {'time': '09:00', 'free': true},
        {'time': '12:30', 'free': false},
        {'time': '13:00', 'free': true},
        {'time': '18:15', 'free': true},
      ],
      'closed': null,
    };
    expect(freeTimes(reply), ['09:00', '13:00', '18:15']);
    expect(timeGroups(freeTimes(reply)).map((g) => '${g.$1} ${g.$2.join(',')}'), ['Morning 09:00', 'Afternoon 13:00', 'Evening 18:15']);
    expect(noTimesReason(reply), isNull);
    expect(noTimesReason({'times': [], 'closed': 'not_taking'}), startsWith('Not taking bookings'));
    expect(noTimesReason({'times': [], 'closed': 'too_long'}), contains('Choose fewer'));
    expect(
      noTimesReason({
        'times': [
          {'time': '09:00', 'free': false},
        ],
        'closed': null,
      }),
      startsWith('Fully booked'),
    );
  });

  test('the booking body', () {
    expect(bookBody(day: DateTime(2027, 1, 6), time: '10:15', serviceIds: [1, 2], note: '  TN 67 AB 1234 '), {
      'date': '2027-01-06',
      'time': '10:15',
      'service_ids': [1, 2],
      'note': 'TN 67 AB 1234',
    });
    expect(bookBody(day: DateTime(2027, 1, 6), time: '10:15', serviceIds: [1]).containsKey('note'), isFalse);
  });

  test('an appointment reads as booked, done, missed or cancelled', () {
    final now = DateTime(2027, 1, 6, 9, 0);
    final a = {'start': '2027-01-06 10:00:00', 'end': '2027-01-06 10:45:00', 'status': 'confirmed', 'services': 'Haircut, Shave', 'total': 210};
    expect(appointmentState(a, now: now), 'Booked');
    expect(appointmentState({...a, 'attendance': 'done'}, now: now), 'Done');
    expect(appointmentState({...a, 'attendance': 'no_show'}, now: now), 'Missed');
    expect(appointmentState({...a, 'status': 'cancelled'}, now: now), 'Cancelled');
    expect(appointmentState(a, now: DateTime(2027, 1, 7)), 'Past');
    expect(appointmentWhen(a, now: now), 'Today · 10–10:45 AM');
    expect(appointmentLine(a), 'Haircut, Shave · ₹210 · pay at the shop');
    final row = appointmentFromBooking({
      'id': 126,
      'type': 'appointment',
      'court_name': 'Style Zone Salon',
      'start_time': '2026-12-31 10:00:00',
      'end_time': '2026-12-31 11:00:00',
      'event_type': 'Hair colour',
      'total_price': '500.00',
      'status': 'confirmed',
    });
    expect(row['place'], 'Style Zone Salon');
    expect(row['total'], 500);
    expect(isAppointmentRow({'type': 'appointment'}), isTrue);
    expect(isAppointmentRow({'type': 'hourly'}), isFalse);
  });

  test('Upcoming shows an appointment and opens it', () {
    final card = upcomingCard({
      'kind': 'appointment',
      'appointment_id': 126,
      'venue': 'Style Zone Salon',
      'start': '2027-01-06 10:00:00',
      'end': '2027-01-06 11:00:00',
      'services': 'Hair colour',
      'total': 500,
    }, now: DateTime(2027, 1, 5, 18));
    expect(card.top, 'Tomorrow');
    expect(card.title, 'Style Zone Salon');
    expect(card.line, '10–11 AM · Hair colour · ₹500 at the shop');
    expect(card.route, '/appointments/126');
  });

  test('times come by hour, taken ones kept so they show greyed', () {
    final reply = {
      'times': [
        {'time': '09:00', 'free': false},
        {'time': '09:15', 'free': true},
        {'time': '09:30', 'free': false},
        {'time': '09:45', 'free': true},
        {'time': '10:00', 'free': false},
        {'time': '10:15', 'free': false},
        {'time': '14:30', 'free': true},
      ],
    };
    final hours = slotHours(reply);
    expect([for (final h in hours) h.hour], [9, 10, 14]);
    expect(hours[0].times.length, 4, reason: 'every quarter-hour stays');
    expect(hours[0].free, 2);
    expect(hours[1].free, 0, reason: 'a full hour still shows, greyed');
    expect(slotTimes(reply).where((t) => !t.free).length, 4);
    expect(openHour(hours, null), 0, reason: 'opens the first hour with a free time');
    expect(openHour(hours, '14:30'), 2, reason: 'opens the hour of the chosen time');
    expect(openHour(slotHours({'times': [{'time': '10:00', 'free': false}, {'time': '11:00', 'free': true}]}), null), 1);
    expect(slotHours(null), isEmpty);
  });

  test('a vehicle drop-off: ready by, pickup, its words', () {
    expect(isDropOff({'dropoff': true}) && !isDropOff({}) && !isDropOff(null), isTrue);
    expect(offersPickup({'dropoff': true, 'pickup': true}) && !offersPickup({'pickup': true}), isTrue);
    expect(readyAbout('09:30', 180), '12:30 PM');
    expect(readyAbout('16:00', 90), '5:30 PM');
    final a = {'dropoff': true, 'start': '2027-01-06 09:30:00', 'end': '2027-01-06 12:30:00', 'ready_by': '2027-01-06 12:30:00', 'ready_set': false, 'status': 'confirmed'};
    expect(readyLine(a), 'Ready by about 12:30 PM');
    expect(readyLine({...a, 'ready_by': '2027-01-06 17:30:00', 'ready_set': true}), 'Ready by 5:30 PM');
    expect(readyLine({...a, 'ready_by': '2027-01-07 11:00:00', 'ready_set': true}, now: DateTime(2027, 1, 6, 8)), 'Ready by Tomorrow, 11 AM');
    expect(appointmentWhen(a, now: DateTime(2027, 1, 6, 8)), 'Today · drop off 9:30 AM');
    final now = DateTime(2027, 1, 6, 8);
    expect(appointmentState({...a, 'attendance': 'arrived'}, now: now), 'Dropped off');
    expect(appointmentState({...a, 'attendance': 'ready'}, now: now), 'Ready to collect');
    expect(bookBody(day: DateTime(2027, 1, 6), time: '09:30', serviceIds: [1], pickupAddress: ' 12, Gandhi Road ', dropBack: true)['pickup'], {'address': '12, Gandhi Road', 'drop': true});
    expect(bookBody(day: DateTime(2027, 1, 6), time: '09:30', serviceIds: [1], pickupAddress: '  ').containsKey('pickup'), isFalse);
  });

  test('a clinic that gives tokens: sessions, the body and the queue', () {
    expect(isTokenClinic({'tokens': {'minutes': 10}}) && !isTokenClinic({'tokens': null}) && !isTokenClinic(null), isTrue);
    final reply = {'sessions': [
      {'no': 0, 'name': 'Morning', 'state': 'open', 'next_token': 13, 'next_time': '2027-01-06 11:00:00', 'left': 17},
      {'no': 1, 'name': 'Evening', 'state': 'full'},
    ]};
    final s = tokenSessions(reply);
    expect(s.length, 2);
    expect(tokenSessionLine(s[0]), 'Next: token 13 · about 11 AM · 17 left');
    expect(tokenSessionLine(s[1]), 'All tokens taken');
    expect(tokenSessionLine({'state': 'over'}), 'Over for today');
    expect(tokenBody(day: DateTime(2027, 1, 6), session: 1, note: ' Fever '), {'date': '2027-01-06', 'session': 1, 'note': 'Fever'});
    expect(tokenBody(day: DateTime(2027, 1, 6), session: 0, serviceIds: [4])['service_ids'], [4]);
    expect(tokenQueueLine({'no': 13, 'serving': 0}), 'Not started yet');
    expect(tokenQueueLine({'no': 13, 'serving': 7, 'ahead': 5}), 'Now serving token 7 · 5 ahead of you');
    expect(tokenQueueLine({'no': 13, 'serving': 12, 'ahead': 0}), 'Now serving token 12 · you are next');
    expect(tokenQueueLine({'no': 13, 'serving': 13}), 'Your turn now');
    expect(appointmentWhen({'start': '2027-01-06 11:00:00', 'token': {'no': 13}}, now: DateTime(2027, 1, 6, 8)), 'Today · Token 13 · about 11 AM');
  });

  test('picking a person, or anyone free', () {
    final people = peopleOf({'people': [{'id': 3, 'name': 'Ravi'}, {'id': 4, 'name': 'Selvi'}]});
    expect(people.length, 2);
    expect(peopleOf(null), isEmpty);
    expect(withWhom(people, 4), 'with Selvi');
    expect(withWhom(people, null), 'with anyone free');
    expect(bookBody(day: DateTime(2027, 1, 6), time: '10:00', serviceIds: [1], personId: 3)['person_id'], 3);
    expect(bookBody(day: DateTime(2027, 1, 6), time: '10:00', serviceIds: [1]).containsKey('person_id'), isFalse);
  });

  test('how to get ready, and how late a fasting test can start', () {
    expect(prepNotes([{'prep': '12 hours fasting.'}, {'name': 'Thyroid'}, {'prep': '12 hours fasting.'}, {'prep': ' '}]), ['12 hours fasting.']);
    expect(bookByLine({'latest_start': '10:30'}), 'These services start by 10:30 AM.');
    expect(bookByLine({'latest_start': null}), isNull);
    expect(bookByLine(null), isNull);
  });


  group('Book again', () {
    test('the link carries the last services, or none', () {
      expect(bookAgainLink({'place_id': 108, 'items': [{'id': 3, 'name': 'Haircut'}, {'id': 7, 'name': 'Shave'}]}), '/places/108?again=3,7');
      expect(bookAgainLink({'place_id': 108, 'items': []}), '/places/108');
      expect(bookAgainLink({'place_id': 108}), '/places/108');
    });
    test('the ids in the link are read, junk dropped', () {
      expect(againIds('3,7'), [3, 7]);
      expect(againIds(' 3 , x, -1, 0,9'), [3, 9]);
      expect(againIds(null), isEmpty);
    });
    test('only services still on the menu are chosen, at most the limit', () {
      final menu = [for (final id in [3, 7, 9]) {'id': id, 'name': 's$id'}];
      expect(startPicks(menu, [7, 42, 3, 7], 5), [7, 3]);
      expect(startPicks(menu, [3, 7, 9], 2), [3, 7]);
      expect(startPicks(menu, [42], 5), isEmpty);
      expect(startPicks([{'id': 5, 'name': 'Only'}], const [], 5), [5]);
      expect(startPicks([{'id': 5, 'name': 'Only'}], [42], 5), [5]);
    });
  });

  group('AI assistant confirm link', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1800000000 * 1000);
    test('fills in the services, day and time', () {
      final f = linkFill({'s': '1,2', 'day': '2027-01-04', 'at': '16:00', 'until': '1800001800'}, now)!;
      expect(f['prefill'], {'date': '2027-01-04', 'services': [1, 2], 'time': '16:00'});
      expect(f['missing'], isEmpty);
    });
    test('a function, meals and guests for caterers', () {
      final f = linkFill({'day': '2027-01-27', 'fn': 'Wedding', 'meals': 'lunch,junk', 'guests': '300', 'until': '1800001800'}, now)!;
      expect(f['prefill'], {'date': '2027-01-27', 'function': 'Wedding', 'meals': ['lunch'], 'guests': 300});
    });
    test('an expired link fills in nothing', () {
      expect(linkFill({'s': '1', 'day': '2027-01-04', 'until': '1799999999'}, now), {'expired': true});
    });
    test('not from a link, or a bad day: nothing', () {
      expect(linkFill({'again': '1,2'}, now), isNull);
      expect(linkFill({'day': '4/1', 'until': '1800001800'}, now), isNull);
      expect(linkFill({'day': '2027-01-04', 'at': '9pm', 'guests': '-3', 'until': '1800001800'}, now)!['prefill'], {'date': '2027-01-04'});
    });
  });
}
