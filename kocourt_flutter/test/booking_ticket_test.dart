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
    expect(ticket.amount, '₹500');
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

  test('the cancel confirmation shows the terms saved at checkout', () {
    const policy = '{"policy":{"cancellation.enabled":true,"cancellation.full_hours":24,"cancellation.partial_percent":50,"cancellation.partial_hours":6,"cancellation.late_percent":0,"refund.expected_days":5}}';
    expect(cancelTermsBody({'commerce_snapshot': policy}), contains('Full refund up to 24 h before play'));
    expect(cancelTermsBody({'commerce_snapshot': '{"policy":{"cancellation.enabled":false}}'}), isNull);
    expect(cancelTermsBody({'commerce_snapshot': policy, 'collection_method': 'pay_at_venue'}), 'Nothing has been paid yet, so there is no refund.');
    expect(cancelTermsBody({'commerce_snapshot': null}), 'Any refund is reviewed after you cancel.');
    expect(cancelTermsBody({'commerce_snapshot': 'not json'}), 'Any refund is reviewed after you cancel.');
    expect(cancelTermsBody({'commerce_snapshot': null, 'payment_status': 'pending'}), 'Nothing has been paid yet, so there is no refund.');
  });

  test('cancel dialog says what comes back now', () {
    const snapshot = '{"policy":{"cancellation.enabled":true,"cancellation.full_hours":12,"cancellation.partial_hours":6,'
        '"cancellation.partial_percent":50,"cancellation.late_percent":0,"cancellation.fee_refund":"full_refund_only","refund.expected_days":7},'
        '"price":{"venue":{"total":40000},"fee":{"total":2000}}}';
    final now = DateTime(2026, 12, 18, 8);
    Map<String, dynamic> at(String start) => {'commerce_snapshot': snapshot, 'start_time': start};
    expect(cancelRefundPaise(at('2026-12-19 08:00:00'), now: now), 42000, reason: 'full refund includes the fee');
    expect(cancelRefundPaise(at('2026-12-18 16:00:00'), now: now), 20000, reason: 'half the court price, fee kept');
    expect(cancelRefundPaise(at('2026-12-18 11:00:00'), now: now), 0);
    expect(cancelTermsBody(at('2026-12-18 11:00:00'), now: now), startsWith('If you cancel now, nothing is refunded.'));
    expect(cancelTermsBody(at('2026-12-18 16:00:00'), now: now), startsWith('If you cancel now, ₹200 comes back to you.'));
  });

  test('price label never says paid for money not received', () {
    expect(bookingPriceLabel({'payment_status': 'paid'}), 'paid');
    expect(bookingPriceLabel({'payment_status': 'demo'}), 'paid');
    expect(bookingPriceLabel({'payment_status': 'pending'}), 'pending');
    expect(bookingPriceLabel({'payment_status': 'pending', 'collection_method': 'pay_at_venue'}), 'to pay');
  });

  test('the split is who is in, or the planned split when larger', () {
    expect(squadSplitWays(1, 4), 4);
    expect(squadSplitWays(5, 4), 5);
    expect(squadSplitWays(2, null), 2);
    expect(perHeadRupees(300, squadSplitWays(1, 4)), 75);
  });
}
