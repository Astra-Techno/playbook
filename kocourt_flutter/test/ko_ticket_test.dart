import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/core/lang.dart';
import 'package:kocourt/screens/bookings/ko_ticket.dart';
import 'package:kocourt/screens/bookings/wallet.dart';

void main() {
  tearDown(() => playerLanguage.value = 'en');
  final now = DateTime(2026, 12, 28, 15, 50);

  test('times read short', () {
    expect(ticketTimeRange(DateTime(2026, 12, 29, 18), DateTime(2026, 12, 29, 19)), '6–7 PM');
    expect(ticketTimeRange(DateTime(2026, 12, 29, 9, 30), DateTime(2026, 12, 29, 10, 15)), '9:30–10:15 AM');
    expect(ticketTimeRange(DateTime(2026, 12, 29, 11), DateTime(2026, 12, 29, 13)), '11 AM–1 PM');
    expect(ticketTimeRange(DateTime(2026, 12, 29, 18), null), '6 PM');
    expect(ticketDate(DateTime(2026, 12, 29)), '29 Dec');
    expect(ticketWeekday(DateTime(2026, 12, 29)), 'TUE');
  });

  test('the countdown and the badge', () {
    expect(ticketCountdown(DateTime(2026, 12, 28, 18), now), 'Starts in 2h 10m');
    expect(ticketCountdown(DateTime(2026, 12, 28, 16, 15), now), 'Starts in 25m');
    expect(ticketCountdown(DateTime(2026, 12, 29, 18), now), 'Starts in 1d 2h');
    expect(ticketBadge('cancelled', DateTime(2026, 12, 29, 18), null, now), 'Cancelled');
    expect(ticketBadge('confirmed', DateTime(2026, 12, 28, 15), DateTime(2026, 12, 28, 16), now), 'On now');
    expect(ticketBadge('confirmed', DateTime(2026, 12, 28, 14), DateTime(2026, 12, 28, 15), now), isNull);
  });

  test('see you when', () {
    expect(seeYouWhen(DateTime(2026, 12, 28, 18), now), 'See you today');
    expect(seeYouWhen(DateTime(2026, 12, 29, 18), now), 'See you tomorrow');
    expect(seeYouWhen(DateTime(2027, 1, 2, 18), now), 'See you on 2 Jan');
  });

  test('the calendar link holds the booking', () {
    final link = calendarLink(title: 'Ace Arena', start: DateTime.utc(2026, 12, 29, 12, 30), where: 'Anna Nagar');
    expect(link.host, 'calendar.google.com');
    expect(link.queryParameters['action'], 'TEMPLATE');
    expect(link.queryParameters['dates'], '20261229T123000Z/20261229T133000Z');
    expect(link.queryParameters['location'], 'Anna Nagar');
  });

  test('every kind of booking becomes a wallet entry', () {
    final sports = walletEntry({
      'id': 1067,
      'court_name': 'Ace Arena',
      'sub_court_name': 'Court 1',
      'start_time': '2026-12-29 18:00:00',
      'end_time': '2026-12-29 19:00:00',
      'kind': 'Sports venue',
    });
    expect(sports.route, '/booking-confirmation/1067');
    expect(sports.line, '6–7 PM · Court 1');
    expect(sports.passId, 1067);

    final shop = walletEntry({'id': 5, 'type': 'appointment', 'court_name': 'Style Salon', 'start_time': '2026-12-30 10:00:00', 'end_time': '2026-12-30 10:45:00'});
    expect(shop.route, '/appointments/5');
    expect(shop.chip, 'Pay at the shop');

    final visit = walletEntry({'id': 9, 'type': 'visit', 'court_name': 'Quick Fix', 'start_time': '2026-12-30 10:00:00', 'end_time': '2026-12-30 12:00:00'});
    expect(visit.route, '/visits/9');
    expect(visit.passId, isNull);
    expect(visit.line, 'Comes home 10 AM–12 PM');
  });

  test('the next card says when', () {
    expect(nextKicker(DateTime(2026, 12, 28, 18), now), 'TODAY · IN 2H 10M');
    expect(nextKicker(DateTime(2026, 12, 29, 18), now), 'TOMORROW · 6 PM');
    expect(nextKicker(DateTime(2026, 12, 30, 9, 30), now), 'WED 30 DEC · 9:30 AM');
  });

  test('tickets read in Tamil', () {
    playerLanguage.value = 'ta';
    expect(seeYouWhen(DateTime(2026, 12, 29, 18), now), 'நாளை சந்திப்போம்');
    expect(tr('Your ticket'), 'உங்கள் டிக்கெட்');
  });
}
