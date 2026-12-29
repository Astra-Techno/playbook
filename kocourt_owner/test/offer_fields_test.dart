import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/offer_fields.dart';

void main() {
  test('a weekday evening offer: the body the server takes and what customers see', () {
    final d = OfferDraft()
      ..kind = 'percent'
      ..value = 20
      ..maxOff = 100
      ..days = '1111100'
      ..fromHour = 17
      ..toHour = 20;
    expect(d.problem(), isNull);
    expect(d.body(), {
      'kind': 'percent', 'value': 20, 'max_off': 100, 'days': '1111100', 'start_minute': 1020, 'end_minute': 1200, 'audience': 'everyone',
    });
    expect(d.badge, '20% OFF');
    expect(d.title, '20% off');
    expect(d.line, 'Mon–Fri, 5 PM–8 PM · Up to ₹100');
  });

  test('stamp cards, first visits and codes', () {
    final stamp = OfferDraft()..kind = 'nth_free'..value = 6;
    expect(stamp.title, '6th game free');
    expect(stamp.line, '5 games, then one free');
    expect(stamp.body().containsKey('max_off'), isFalse);
    final first = OfferDraft()..kind = 'first_visit'..value = 100..audience = 'code';
    expect(first.body()['audience'], 'new', reason: 'a first visit is always for new customers');
    final code = OfferDraft()..audience = 'code'..code = 'ab';
    expect(code.problem(), 'A code is 4 to 20 letters and numbers');
    code.code = 'smash20';
    expect(code.body()['code'], 'SMASH20');
  });

  test('what is wrong is said before sending', () {
    expect((OfferDraft()..value = 95).problem(), 'Percent off must be 1 to 90');
    expect((OfferDraft()..days = '0000000').problem(), 'Pick at least one day');
    expect((OfferDraft()..fromHour = 20..toHour = 17).problem(), 'The end time must be after the start time');
    expect((OfferDraft()..kind = 'nth_free'..value = 1).problem(), 'Every Nth game free: N must be 2 to 20');
    expect(ordinal(2), '2nd');
    expect(ordinal(11), '11th');
    expect(hourLabel(0), '12 AM');
    expect(hourLabel(24), '12 AM');
    expect(estimateLine({'bookings': 62, 'off': 4960}), 'In the last 30 days, 62 bookings were in these hours: about ₹4,960 off if every one used it.');
  });
}
