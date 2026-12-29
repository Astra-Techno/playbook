import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/core/lang.dart';
import 'package:kocourt/core/tamil.dart';
import 'package:kocourt/screens/search/search_logic.dart';

void main() {
  setUp(() => playerLanguage.value = 'en');

  test('recent searches: newest first, no repeats in any case, six at most', () {
    var r = <String>[];
    for (final q in ['turf', 'salon', '  Turf  ', 'a', 'hall', 'ac repair', 'cricket', 'pool', 'gym']) {
      r = addRecentSearch(r, q);
    }
    expect(r, ['gym', 'pool', 'cricket', 'ac repair', 'hall', 'Turf']);
    expect(addRecentSearch(['x y'], 'badminton   courts'), ['badminton courts', 'x y']);
  });

  test('filters count what is on and send only that', () {
    const none = SearchFilters();
    expect(none.count, 0);
    expect(none.params(), isEmpty);
    final f = none.copyWith(openNow: true, price: (300, 700), km: () => 5, features: {'parking', 'indoor'}, sort: 'cheap');
    expect(f.count, 5);
    expect(f.params(), {'open_now': 1, 'min_price': 300, 'max_price': 700, 'km': 5, 'features': 'indoor,parking', 'sort': 'cheap'});
    expect(f.copyWith(km: () => null).km, isNull);
    expect(f.copyWith(sort: 'near').params().containsKey('sort'), isFalse);
    expect(f == f.copyWith(features: {'indoor', 'parking'}), isTrue);
  });

  test('quick chips turn their filter on and off', () {
    var f = const SearchFilters();
    for (final c in ['open', 'offers', 'under', 'rating']) {
      f = quickToggle(f, c);
      expect(quickOn(f, c), isTrue, reason: c);
    }
    expect(f.params(), {'open_now': 1, 'offers': 1, 'max_price': 500, 'min_rating': 4.0});
    f = quickToggle(f, 'under');
    expect(f.maxPrice, isNull);
    expect(quickOn(f.copyWith(price: (300, 700)), 'under'), isFalse, reason: 'a band from the sheet is not the chip');
  });

  test('result lines: price, distance and rating, free hour', () {
    expect(resultPrice({'from_price': 400, 'unit': 'hour'}), '₹400/hr');
    expect(resultPrice({'from_price': 250, 'unit': 'job'}), 'From ₹250');
    expect(resultPrice({'from_price': null}), '');
    expect(resultLine({'distance_km': 1.2, 'rating': 4.6, 'reviews': 212}), '1.2 km · ★ 4.6 (212)');
    expect(resultLine({'distance_km': null, 'rating': null, 'location': 'Kilpauk'}), 'Kilpauk');
    expect(resultHour({'free': {'day': 0, 'at': '18:00'}}), 18);
    expect(resultHour({'free': {'day': 1, 'at': '09:00'}}), isNull);
    expect(resultHour({'free': null}), isNull);
  });

  test('typed letters are bold in a suggestion', () {
    expect(matchParts('Badminton', 'badm'), [('Badm', true), ('inton', false)]);
    expect(matchParts('Smash Badminton Arena', 'bad'), [('Smash ', false), ('Bad', true), ('minton Arena', false)]);
    expect(matchParts('Salon', 'xyz'), [('Salon', false)]);
  });

  test('every new line has Tamil', () {
    final lines = [
      'Badminton, salon, wedding hall…', 'Recent', 'Trending near you', 'Browse', 'Search for “{0}”', '{0} near you',
      'No match yet. Press search to look everywhere.', 'Filters', 'Filters · {0}', 'Open now', 'Offers', 'Under {0}', '4+ ★',
      'Nearest', 'Cheapest', 'Top rated', 'Free soonest', 'Indoor', 'Parking', 'Floodlights', 'Coaching', '{0}+', 'Any',
      '{0}/hr', 'From {0}', '1 place', '{0} places', 'Sort', 'Full today', 'Nothing matches these filters.',
      'Nothing found near you. Try another word.', 'Clear filters', 'Showing {0} of {1}. Add a filter to see fewer.',
      'Clear all', 'When', 'How far', 'Price', 'More', 'Has offers', 'Show places', 'Show 1 place', 'Show {0} places',
      "Couldn't load. Check your connection.", 'Try again', 'Clear', 'Back',
    ];
    expect(lines.where((l) => !playerTamil.containsKey(l)), isEmpty);
  });
}
