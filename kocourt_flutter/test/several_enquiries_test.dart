import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/places/places_logic.dart';

void main() {
  test('other businesses to ask: not this one, with room, a few', () {
    final reply = {
      'places': [
        {'id': 9, 'name': 'This one', 'free_sessions': 2},
        {'id': 91, 'name': 'Annapoorna', 'free_sessions': 1},
        {'id': 92, 'name': 'Full', 'free_sessions': 0},
        for (var i = 0; i < 10; i++) {'id': 100 + i, 'name': 'More $i'},
      ],
    };
    final others = otherChoices(reply, 9);
    expect(others.first['id'], 91);
    expect(others.map((p) => p['id']), isNot(contains(9)));
    expect(others.map((p) => p['id']), isNot(contains(92)));
    expect(others.length, 6);
    expect(otherChoices(null, 9), isEmpty);
  });

  test('enquiries sent together are grouped, cheapest price first', () {
    final rows = <Map<String, dynamic>>[
      {'id': 1, 'request_key': 'r1', 'status': 'new'},
      {
        'id': 2,
        'status': 'quoted',
        'quote': {'price': 9000},
      },
      {
        'id': 3,
        'request_key': 'r1',
        'status': 'quoted',
        'quote': {'price': 150000},
      },
      {
        'id': 4,
        'request_key': 'r1',
        'status': 'quoted',
        'quote': {'price': 135000},
      },
    ];
    final groups = enquiryGroups(rows);
    expect(groups.length, 2);
    expect(groups[0].map((e) => e['id']), [4, 3, 1]);
    expect(groups[1].map((e) => e['id']), [2]);
    expect(cheapestQuote(groups[0]), 4);
    expect(cheapestQuote(groups[1]), isNull, reason: 'one price has nothing to compare');
  });

  test('the businesses not chosen read "You chose another"', () {
    final all = <Map>[
      {'id': 1, 'request_key': 'r1', 'status': 'booked'},
      {'id': 2, 'request_key': 'r1', 'status': 'withdrawn'},
      {'id': 3, 'status': 'withdrawn'},
    ];
    expect(enquiryWordAmong(all[1], all), 'You chose another');
    expect(enquiryWordAmong(all[2], all), 'Withdrawn');
    expect(enquiryWordAmong(all[0], all), 'Booked');
  });
}
