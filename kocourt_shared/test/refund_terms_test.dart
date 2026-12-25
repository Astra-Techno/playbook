import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  const policy = {
    'cancellation.enabled': true,
    'cancellation.full_hours': 12,
    'cancellation.partial_hours': 6,
    'cancellation.partial_percent': 50,
    'cancellation.late_percent': 0,
    'cancellation.fee_refund': 'full_refund_only',
    'refund.expected_days': 7,
  };
  final now = DateTime(2026, 12, 25, 9);

  tearDown(() => playerLanguage.value = 'en');

  test('checkout names the clock times for a full and a part refund', () {
    expect(refundLines(policy, starts: [DateTime(2026, 12, 26, 18)], now: now, feePaise: 1000), [
      'Cancel before 6 AM tomorrow: full refund',
      'Cancel before 12 PM tomorrow: 50% refund',
      'After that: no refund',
      'The KoCourt fee comes back only with a full refund',
      'If the venue cancels, you get the full amount back',
      'Refunds reach your payment method in about 7 working days',
    ]);
  });

  test('a cut-off that has gone is left out, and a game too close says so', () {
    expect(refundLines(policy, starts: [DateTime(2026, 12, 25, 18)], now: now).first, 'Cancel before 12 PM today: 50% refund');
    expect(refundLines(policy, starts: [DateTime(2026, 12, 25, 12)], now: now).first, 'No refund if you cancel: the game is too close');
  });

  test('separate games say hours before each one; no cancellations says that', () {
    final two = [DateTime(2026, 12, 26, 7), DateTime(2026, 12, 26, 18)];
    expect(refundLines(policy, starts: two, now: now).first, 'Full refund up to 12 hours before each game');
    expect(refundLines({...policy, 'cancellation.enabled': false}, starts: two, now: now).first, 'This venue does not allow cancellations by players');
    expect(refundLines(policy, membership: true, now: now).first, 'Membership cancellations are reviewed by support');
  });

  test('back-to-back hours are one game', () {
    Map<String, String> hour(String a, String b) => {'start_time': '2026-12-26 $a:00', 'end_time': '2026-12-26 $b:00'};
    expect(gameStarts({'slots': [hour('19:00', '20:00'), hour('18:00', '19:00')]}), [DateTime(2026, 12, 26, 18)]);
    expect(gameStarts({'slots': [hour('07:00', '08:00'), hour('18:00', '19:00')]}).length, 2);
    expect(gameStarts({'plan_id': 1}), isEmpty);
  });

  test('Tamil fills in the values, names the day and keeps clock times', () {
    usePlayerTamil(File('assets/i18n/player_ta.json').readAsStringSync());
    expect(tr('{0} courts free', [3]), '3 courts free');
    playerLanguage.value = 'ta';
    expect(tr('{0} courts free', [3]), '3 கோர்ட்டுகள் காலி');
    expect(tr('A line nobody translated'), 'A line nobody translated');
    expect(trDay(DateTime(2026, 12, 25), now: now), 'இன்று');
    expect(trDay(DateTime(2026, 12, 30), now: now), 'புதன் 30 டிச.');
    expect(trMoment(DateTime(2026, 12, 26, 6), now: now), 'நாளை 6 AM');
    expect(refundLines(policy, starts: [DateTime(2026, 12, 26, 18)], now: now).first, contains('நாளை 6 AM'));
  });
}
