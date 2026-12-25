import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/search/court_list_params.dart';

void main() {
  test('view all asks for the public venue list', () {
    expect(courtListParams(), isEmpty);
    expect(courtListParams(query: '  ', type: 'All'), isEmpty);
  });

  test('a place and a sport narrow the list', () {
    expect(courtListParams(query: ' Chennai ', type: 'badminton'), {
      'location': 'Chennai',
      'type': 'badminton',
    });
  });

  test('venues free at an hour, for every sport or one', () {
    final all = freeAtParams('2026-12-26', 7, 13.08, 80.21);
    expect(all['start'], '07:00');
    expect(all.containsKey('type'), isFalse);
    expect(freeAtParams('2026-12-26', 19, 13.08, 80.21, type: 'shuttle')['type'], 'shuttle');
  });
}
