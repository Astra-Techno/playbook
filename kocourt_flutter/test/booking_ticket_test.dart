import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/bookings/booking_ticket.dart';

void main() {
  test('a verify response yields booking ids', () {
    expect(bookingIdsFromVerify({'booking_ids': [12, '13', 0, 'no']}), [12, 13]);
    expect(bookingIdsFromVerify({'message': 'ok'}), isEmpty);
  });

  test('a booking row becomes a ticket', () {
    final ticket = ticketFromBooking({
      'id': 12,
      'court_name': 'KO Arena',
      'court_location': 'Anna Nagar, Chennai',
      'space_name': 'Court 1',
      'start_time': '2026-11-07 18:00:00',
      'end_time': '2026-11-07 19:00:00',
      'total_price': '500.00',
      'status': 'confirmed',
    });
    expect(ticket.venue, 'KO Arena');
    expect(ticket.place, 'Anna Nagar, Chennai');
    expect(ticket.date, '7 Nov 2026');
    expect(ticket.time, '6:00 PM – 7:00 PM');
    expect(ticket.space, 'Court 1');
    expect(ticket.amount, '₹500.00');
    expect(ticket.id, 12);
  });

  test('slots the server skipped after payment are named', () {
    expect(skippedSlotsNotice({'booking_ids': [1], 'skipped': []}), isNull);
    expect(skippedSlotsNotice(null), isNull);
    expect(
      skippedSlotsNotice({'skipped': ['2026-12-05 18:00:00', '2026-12-05 19:00:00 (members only)', 'add-ons (sold out, refunded)']}),
      'Not booked: 6:00 PM, 7:00 PM (members only), add-ons (sold out, refunded). That part of your payment is being refunded.',
    );
  });

  test('a pay-at-venue booking is not shown as paid', () {
    // The server stores these with payment_status "paid"; collection_method says otherwise.
    expect(bookingPaymentLine({'total_price': 600, 'payment_status': 'paid', 'collection_method': 'pay_at_venue'}), 'Pay ₹600 at the venue');
    expect(bookingPaymentLine({'total_price': 600, 'payment_status': 'paid', 'collection_method': 'cash'}), 'Paid ₹600');
    expect(bookingPaymentLine({'total_price': 600, 'payment_status': 'paid'}), 'Paid ₹600');
    expect(bookingPaymentLine({'total_price': 600, 'payment_status': 'pending'}), '₹600 · payment pending');
    expect(paysAtVenue({'collection_method': 'pay_at_venue'}), isTrue);
    expect(paysAtVenue({'collection_method': null}), isFalse);
  });
}
