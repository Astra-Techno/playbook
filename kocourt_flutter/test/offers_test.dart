import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/court_details/offers_here.dart';
import 'package:kocourt/screens/profile/rewards_screen.dart';

void main() {
  final evening = {
    'kind': 'percent', 'value': 20, 'max_off': 100, 'days': '1111100', 'start_minute': 1020, 'end_minute': 1200,
    'starts_on': '2027-01-01', 'ends_on': '2027-12-31', 'audience': 'everyone',
  };

  test('an offer covers its days, hours and dates only', () {
    // 2027-03-02 is a Tuesday, 2027-03-06 a Saturday.
    expect(offerCovers(evening, '2027-03-02', 18), isTrue);
    expect(offerCovers(evening, '2027-03-02', 20), isFalse, reason: '8 PM is the end, not in it');
    expect(offerCovers(evening, '2027-03-02', 16), isFalse);
    expect(offerCovers(evening, '2027-03-06', 18), isFalse);
    expect(offerCovers(evening, '2028-01-04', 18), isFalse);
    expect(offerCovers({...evening, 'start_minute': null}, '2027-03-02', 9), isTrue);
  });

  test('the slot grid shows the best price anyone gets by itself, as the server does', () {
    expect(offerHourPrice([evening], '2027-03-02', 18, 400), 320);
    expect(offerHourPrice([evening], '2027-03-02', 18, 800), 700, reason: 'up to ₹100');
    expect(offerHourPrice([evening], '2027-03-06', 18, 400), isNull);
    expect(offerHourPrice([{...evening, 'audience': 'code'}], '2027-03-02', 18, 400), isNull);
    expect(offerHourPrice([{...evening, 'kind': 'nth_free', 'value': 6}], '2027-03-02', 18, 400), isNull);
    expect(offerHourPrice([evening, {...evening, 'kind': 'flat', 'value': 150, 'max_off': null}], '2027-03-02', 18, 400), 250);
  });

  test('tags, stamp lines and numbers', () {
    expect(offerTag(evening), 'AUTO');
    expect(offerTag({...evening, 'kind': 'nth_free'}), 'STAMP');
    expect(offerTag({...evening, 'kind': 'first_visit'}), 'NEW');
    expect(stampLine(4, 5), '1 more game, then one free');
    expect(stampLine(2, 5), '3 more games, then one free');
    expect(stampLine(5, 5), 'Your next game is free');
    expect(formatCount(1240), '1,240');
    expect(formatCount(1234567), '1,234,567');
    expect(formatCount(80), '80');
  });
}
