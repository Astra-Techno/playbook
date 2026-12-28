import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/sections_logic.dart';
import 'package:kocourt/screens/places/places_logic.dart' show placesMatching;
import 'package:kocourt/core/lang.dart' show playerLanguage;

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

  test('section landing: free further on names the weekday', () {
    // 10 Feb 2027 is a Wednesday: three days on is Saturday.
    expect(freeWhenLine({'free': {'day': 3, 'at': '09:00'}}, now: now), 'Sat 9 AM');
    expect(freeWhenLine({'free': {'day': 3, 'at': null}}, now: now), 'Free Sat');
    expect(freeWhenLine({'free': {'day': 1, 'at': null}}, now: now), 'Free tomorrow');
    expect(freeWhenLine({'free': null}, now: now), '');
  });

  test('section landing: chips, sorts and which sections have a free row', () {
    expect(sectionFreeDays.map(sectionDayChip), ['Today', 'Tomorrow', 'This weekend']);
    expect(sectionFreeTitle('weekend'), 'Free this weekend');
    expect(sectionFreeTitle('odd'), 'Free right now');
    expect(sectionSorts.map(sectionSortLabel), ['Nearby', 'Best rated', 'Lowest price']);
    expect(sectionHasFreeRow('beauty') && sectionHasFreeRow('venues'), isTrue);
    expect(sectionHasFreeRow('learning') || sectionHasFreeRow('sports'), isFalse);
  });

  test('section landing: rating line and search', () {
    expect(ratingLine({'rating': 4.5, 'reviews': 12}), '★ 4.5 (12)');
    expect(ratingLine({'rating': 4, 'reviews': 0}), '★ 4');
    expect(ratingLine({'rating': null, 'reviews': 0}), '');
    final places = [
      {'name': 'Style Zone Salon', 'location': 'Bazaar St, Sivakasi'},
      {'name': 'Glow Studio', 'location': 'Virudhunagar', 'landmark': 'Near bus stand'},
    ];
    expect(placesMatching(places, '').length, 2);
    expect(placesMatching(places, ' SIVAKASI ').single['name'], 'Style Zone Salon');
    expect(placesMatching(places, 'bus').single['name'], 'Glow Studio');
    expect(placesMatching(places, 'spa'), isEmpty);
  });

  test('section greeting: says what each section is for', () {
    expect(sectionGreeting('sports', 'Ravi'), 'Game on, Ravi');
    expect(sectionGreeting('venues', 'Ravi'), 'Plan your event, Ravi');
    expect(sectionGreeting('events', 'Ravi'), 'Make it a day to remember');
    expect(sectionGreeting('repairs', 'Ravi'), sectionGreeting('home', 'Ravi'));
    expect(sectionGreeting('pets', 'Ravi'), 'Hello, Ravi');
    expect(sectionGreeting('beauty', ''), 'Look your best');
    expect(sectionGreeting('everyday', '  '), 'What do you need today?');
  });

  test('home rows: banners and collections need a title; bad replies give empty rows', () {
    final rows = homeRows({
      'banners': [
        {'title': 'Halls with dates still free', 'section': 'venues', 'tone': 'navy'},
        {'title': '  ', 'section': 'sports'},
        'junk',
      ],
      'collections': [
        {'title': 'Weekend turfs', 'section': 'sports', 'count': 6},
      ],
      'trending': [
        {'id': 3, 'name': 'Glow Salon', 'booked_week': 48},
      ],
      'top_rated': [
        {'id': 4, 'name': 'Lakshmi Mahal', 'rating': 4.8, 'reviews': 31},
      ],
    });
    expect(rows.banners.map((b) => b['title']), ['Halls with dates still free']);
    expect(rows.collections.single['count'], 6);
    expect(rows.trending.single['booked_week'], 48);
    expect(rows.topRated.single['rating'], 4.8);
    for (final bad in [null, 'oops', <dynamic>[], {'banners': 'x'}]) {
      final r = homeRows(bad);
      expect([r.banners, r.collections, r.trending, r.topRated].every((l) => l.isEmpty), isTrue);
    }
  });

  test('home card words: Tamil when the admin gave it and the reader chose Tamil', () {
    addTearDown(() => playerLanguage.value = 'en');
    final card = {'title': 'Weekend turfs', 'title_ta': 'வார இறுதி டர்ஃப்கள்', 'line': 'Book now', 'line_ta': ''};
    expect(cardText(card, 'title'), 'Weekend turfs');
    playerLanguage.value = 'ta';
    expect(cardText(card, 'title'), 'வார இறுதி டர்ஃப்கள்');
    expect(cardText(card, 'line'), 'Book now', reason: 'no Tamil given: English');
    expect(cardText(card, 'badge'), '');
  });

  test('home card colours: each tone has two colours; unknown tones are navy', () {
    for (final tone in ['navy', 'blue', 'bronze', 'wine', 'green', 'plum']) {
      expect(cardTone(tone), hasLength(2));
    }
    expect(cardTone('neon'), cardTone('navy'));
    expect(cardTone(null), cardTone('navy'));
    expect(cardTone('navy').last.toARGB32(), 0xFF16284C);
  });

  test('booked and count lines', () {
    expect(bookedLine(48), 'Booked 48 times this week');
    expect(bookedLine('2'), 'Booked 2 times this week');
    expect(bookedLine(1), 'Booked once this week');
    expect(bookedLine(0), '');
    expect(bookedLine(null), '');
    expect(collectionCountLine(12), '12 places');
    expect(collectionCountLine(1), '1 place');
    expect(collectionCountLine(0), '');
  });
}
