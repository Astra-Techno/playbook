import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/sections_logic.dart';

void main() {
  final now = DateTime(2027, 2, 10, 9);

  test('sections: sports is always there and first when the server leaves it out', () {
    expect(sectionRows(null).map((s) => s['key']), ['sports']);
    final rows = sectionRows({
      'sections': [
        {
          'key': 'venues',
          'count': 3,
          'kinds': [
            {'key': 'hall'},
            {'key': 'farmhouse'},
          ],
        },
        {
          'key': 'events',
          'count': 1,
          'kinds': [
            {'key': 'caterer'},
          ],
        },
        {'nope': 1},
      ],
    });
    expect(rows.map((s) => s['key']), ['sports', 'venues', 'events']);
    expect(sectionKinds(rows[1]), ['hall', 'farmhouse']);
    expect(sectionKinds(null), isEmpty);
    expect(sectionTab('events'), 'Wedding services');
  });

  test('sections: the saved one opens while it is still near, else the first', () {
    final rows = sectionRows({
      'sections': [
        {'key': 'sports'},
        {'key': 'venues'},
      ],
    });
    expect(pickSection('venues', rows), 'venues');
    expect(pickSection('events', rows), 'sports');
    expect(pickSection(null, rows), 'sports');
  });

  test('upcoming: a quote asks to pay, with the price and how long it is held', () {
    final c = upcomingCard({'kind': 'quote', 'enquiry_id': 9, 'venue': 'Sri Murugan Mahal', 'price': 82000, 'expires_at': '2027-02-12 11:00:00'}, now: now);
    expect(c.top, 'Price ready · pay to book');
    expect(c.line, contains('held until Fri 12 Feb'));
    expect(c.urgent, isTrue);
    expect(c.route, '/enquiries');
  });

  test('upcoming: a hall order shows its balance, urgent only within a week', () {
    final order = {
      'kind': 'day',
      'payment_id': 26,
      'venue': 'Sri Murugan Mahal',
      'model': 'session',
      'sessions': 2,
      'event_type': 'Wedding',
      'start': '2027-03-20 06:00:00',
      'end': '2027-03-21 01:00:00',
      'balance': {'installment_id': 22, 'amount': 52500, 'due_at': '2027-02-13 06:00:00'},
    };
    final soon = upcomingCard(order, now: now);
    expect(soon.top, 'Balance due Sat 13 Feb');
    expect(soon.line, startsWith('Wedding · 2 sessions · '));
    expect(soon.line, contains('balance'));
    expect(soon.urgent, isTrue);
    expect(soon.route, '/hall-booking/26');

    final later = upcomingCard({
      ...order,
      'balance': {'amount': 52500, 'due_at': '2027-03-13 06:00:00'},
    }, now: now);
    expect(later.top, 'Sat 20 Mar');
    expect(later.urgent, isFalse);

    final late = upcomingCard({
      ...order,
      'balance': {'amount': 52500, 'due_at': '2027-02-01 06:00:00'},
    }, now: now);
    expect(late.top, 'Balance overdue');
  });

  test('upcoming: a service counts dates; one entered at the desk opens bookings', () {
    final c = upcomingCard({
      'kind': 'day',
      'payment_id': null,
      'venue': 'Sri Lakshmi Caterers',
      'model': 'quote',
      'sessions': 2,
      'start': '2027-02-14 06:00:00',
      'end': '2027-02-15 22:00:00',
    }, now: now);
    expect(c.line, '2 dates');
    expect(c.route, '/bookings');
  });

  test('upcoming: a court booking says the day and the hours', () {
    final c = upcomingCard({
      'kind': 'booking',
      'booking_id': 5,
      'venue': 'Smash Arena',
      'start': '2027-02-11 18:00:00',
      'end': '2027-02-11 19:00:00',
    }, now: now);
    expect(c.top, 'Tomorrow');
    expect(c.line, isNotEmpty);
    expect(c.route, '/booking-confirmation/5');
    expect(
      upcomingRows({
        'items': [
          {'kind': 'booking'},
          {'x': 1},
        ],
      }).length,
      1,
    );
  });

  test('home search finds sections by name, kind and everyday words', () {
    final rows = [
      {'key': 'sports', 'label': 'Sports and fitness', 'kinds': []},
      {'key': 'beauty', 'label': 'Beauty and wellness', 'kinds': [{'key': 'salon', 'label': 'Salon', 'label_ta': 'சலூன்'}]},
      {'key': 'home', 'label': 'Home services', 'kinds': []},
    ];
    expect(searchSections(rows, '').map((h) => h.section), ['sports', 'beauty', 'home']);
    expect(searchSections(rows, 'haircut').map((h) => h.section), ['beauty']);
    expect(searchSections(rows, 'sal').map((h) => h.label), containsAll(['Beauty', 'Salon']));
    expect(searchSections(rows, 'plumber').single.section, 'home');
    expect(searchSections(rows, 'badminton').single.section, 'sports');
    expect(searchSections(rows, 'xyz'), isEmpty);
    expect(sectionTab('foryou'), 'For you');
  });

  test('near you: popular and free rows read from the server, with when and price lines', () {
    final near = nearRows({
      'popular': [
        {'id': 3, 'name': 'Style Zone', 'kind': 'Salon', 'kind_ta': 'சலூன்', 'from_price': 60, 'unit': 'from', 'page': 'place'},
      ],
      'free_now': [
        {'id': 4, 'free': {'day': 0, 'at': '18:30'}, 'from_price': 299, 'unit': 'visit'},
        {'id': 5, 'free': {'day': 1, 'at': null}, 'from_price': 0, 'unit': 'job'},
      ],
    });
    expect(near.popular.single['name'], 'Style Zone');
    expect(near.freeNow.length, 2);
    expect(nearRows(null).popular, isEmpty);
    expect(freeWhenLine(near.freeNow[0]), 'Free 6:30 PM');
    expect(freeWhenLine(near.freeNow[1]), 'Free tomorrow');
    expect(freeWhenLine({'free': {'day': 1, 'at': '09:00'}}), 'Tomorrow 9 AM');
    expect(freeWhenLine({'free': {'day': 0, 'at': null}}), 'Free today');
    expect(nearPriceLine(near.freeNow[0]), '₹299 a visit');
    expect(nearPriceLine(near.freeNow[1]), '');
    expect(nearPriceLine({'from_price': 500, 'unit': 'hour'}), '₹500 an hour');
    expect(nearPriceLine(near.popular.single), 'from ₹60');
    expect(nearKind(near.popular.single), 'Salon');
  });
}
