import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/places/place_page.dart';

void main() {
  test('stats: rating with reviews, the middle number, bookings this month; missing ones left out', () {
    final stats = placeStats({'rating': 4.75, 'reviews': 31, 'booked_month': 18}, middle: capacityStat(1200, 'Seating'));
    expect(stats.map((s) => s.value), ['4.8', '1,200', '18']);
    expect(stats.map((s) => s.label), ['31 reviews', 'seats', 'booked this month']);
    expect(stats.first.star, isTrue);
    expect(stats.last.green, isTrue);

    expect(placeStats({'rating': null, 'reviews': 0, 'booked_month': 0}), isEmpty);
    expect(placeStats({'rating': 5, 'reviews': 1, 'booked_month': 1}).map((s) => s.label), ['1 review', 'booking this month']);
    expect(placeStats(null, middle: capacityStat(0, 'Seating')), isEmpty);
  });

  test('numbers are grouped the Indian way', () {
    expect(groupedNumber(950), '950');
    expect(groupedNumber(1200), '1,200');
    expect(groupedNumber(100000), '1,00,000');
    expect(groupedNumber(12345678), '1,23,45,678');
  });

  test('coming dates: from today on, free, partly free and full; past and closed days left out', () {
    Map<String, dynamic> day(List<(String, String)> sessions) => {
      'sessions': [for (final (name, status) in sessions) {'name': name, 'status': status}],
    };
    final days = {
      '2027-02-01': day([('Morning', 'free')]),
      '2027-02-10': day([('Morning', 'free'), ('Evening', 'free')]),
      '2027-02-11': day([('Morning', 'booked'), ('Evening', 'free')]),
      '2027-02-12': day([('Morning', 'booked'), ('Evening', 'booked')]),
      '2027-02-13': day([]),
      '2027-02-14': day([('Morning', 'free'), ('Evening', 'free'), ('Night', 'booked')]),
      '2027-02-15': day([('Morning', 'free')]),
    };
    final out = comingDates(days, DateTime(2027, 2, 10, 18), max: 4);
    expect(out.map((d) => d.date), ['2027-02-10', '2027-02-11', '2027-02-12', '2027-02-14']);
    expect(out.map((d) => d.state), ['free', 'some', 'full', 'some']);
    // One session left: its name. Several: "Some free".
    expect(out.map((d) => d.word), ['Free', 'Evening', 'Full', 'Some free']);
  });

  test('share text and review month', () {
    expect(placeShareText('Lakshmi Mahal', '/places/7'), 'Lakshmi Mahal on Reservd: https://www.kocourt.com/places/7');
    expect(monthYear('2027-01-15'), 'January 2027');
    expect(monthYear(''), '');
    expect(summaryRating({'rating': 4, 'reviews': 2}), '4.0');
    expect(summaryRating({'rating': 4, 'reviews': 0}), isNull);
  });
}
