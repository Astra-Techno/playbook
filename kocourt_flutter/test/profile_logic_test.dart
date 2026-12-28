import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/profile/profile_logic.dart';

void main() {
  test('profile card counts every kind of booking', () {
    final full = profileCardStats({'bookings': 14, 'places': 5, 'reviews': 3, 'games': 2});
    expect(full.map((s) => '${s.value} ${s.label}'), ['14 bookings this year', '5 places', '3 reviews']);
    final first = profileCardStats({'bookings': 1, 'places': 1, 'reviews': 0});
    expect(first.map((s) => '${s.value} ${s.label}'), ['1 booking this year', '1 place', '0 reviews']);
    // A hall booked for next month counts even though no "game" has been played.
    expect(profileCardStats({'bookings': 1, 'games': 0, 'places': 1}), hasLength(3));
    expect(profileCardStats({'bookings': 0}), isEmpty);
    expect(profileCardStats(null), isEmpty);
  });
}
