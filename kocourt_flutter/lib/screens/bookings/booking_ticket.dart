import 'dart:convert';
import '../../core/lang.dart';

import 'package:kocourt_shared/kocourt_shared.dart' show PaymentService, rupees;
import '../home/home_logic.dart' show kickoffIn;

/// Countdown line on the pass: before, during and after the game.
String passCountdown(DateTime? start, DateTime? end, DateTime now) {
  if (start == null) return '';
  if (now.isBefore(start)) return trf('Starts in {0}', [kickoffIn(start.difference(now))]);
  if (end != null && now.isBefore(end)) return trf('Live now · ends in {0}', [kickoffIn(end.difference(now))]);
  return tr('Finished');
}

class BookingTicket {
  final int id;
  final String venue;
  final String place;
  final String date;
  final String time;
  final String space;
  final String amount;
  final String status;

  const BookingTicket({
    required this.id,
    required this.venue,
    required this.place,
    required this.date,
    required this.time,
    required this.space,
    required this.amount,
    required this.status,
  });
}

List<int> bookingIdsFromVerify(Map<String, dynamic>? data) {
  final raw = data?['booking_ids'];
  if (raw is! List) return [];
  final ids = <int>[];
  for (final item in raw) {
    final id = int.tryParse('$item') ?? 0;
    if (id > 0) ids.add(id);
  }
  return ids;
}

/// Paid slots the server could not book (taken meanwhile, members only) are refunded;
/// the verify reply lists them under "skipped". Null when every slot was booked.
String? skippedSlotsNotice(Map<String, dynamic>? data) {
  final raw = data?['skipped'];
  if (raw is! List || raw.isEmpty) return null;
  // "2026-12-05 18:00:00 (members only)" reads "6:00 PM (members only)".
  final items = [for (final s in raw) '$s'.replaceFirstMapped(RegExp(r'^\d{4}-\d{2}-\d{2} (\d{2}:\d{2}):\d{2}'), (m) => _clock(m[1]!))];
  return trf('Not booked: {0}. That part of your payment is being refunded.', [items.join(', ')]);
}

/// A pay-at-the-venue booking the desk has not collected yet (it is then marked cash or UPI).
bool paysAtVenue(Map<String, dynamic>? booking) => '${booking?['collection_method'] ?? ''}' == 'pay_at_venue';

/// "to pay" at the venue, "paid" once paid, else "pending": never "paid" for money not received.
/// Used by Home's next game and the Bookings list, so the two never disagree.
String bookingPriceLabel(Map<String, dynamic> booking) {
  if (paysAtVenue(booking)) return tr('to pay');
  final status = '${booking['payment_status'] ?? ''}';
  return status == 'paid' || status == 'demo' || status.isEmpty ? 'paid' : 'pending';
}

/// Cancellation terms saved on the booking at checkout (commerce_snapshot.policy), or null.
Map? bookingPolicy(Map<String, dynamic> booking) {
  final raw = booking['commerce_snapshot'];
  try {
    final snapshot = raw is String && raw.isNotEmpty ? jsonDecode(raw) : raw;
    final policy = snapshot is Map ? snapshot['policy'] : null;
    return policy is Map ? policy : null;
  } on FormatException {
    return null;
  }
}

/// What cancelling now gives back, in paise, by the same rule as the server (CommerceSettings::refund),
/// or null when the booking has no checkout snapshot to work it out from.
int? cancelRefundPaise(Map<String, dynamic> booking, {DateTime? now}) {
  final raw = booking['commerce_snapshot'];
  Map? snapshot;
  try {
    final decoded = raw is String && raw.isNotEmpty ? jsonDecode(raw) : raw;
    snapshot = decoded is Map ? decoded : null;
  } on FormatException {
    snapshot = null;
  }
  final policy = snapshot?['policy'];
  final price = snapshot?['price'];
  final start = DateTime.tryParse('${booking['start_time'] ?? ''}'.replaceFirst(' ', 'T'));
  if (policy is! Map || price is! Map || start == null) return null;
  num n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
  final hours = start.difference(now ?? DateTime.now()).inMinutes / 60;
  final percent = hours >= n(policy['cancellation.full_hours'])
      ? 100
      : hours >= n(policy['cancellation.partial_hours'])
          ? n(policy['cancellation.partial_percent'])
          : n(policy['cancellation.late_percent']);
  final feeRule = '${policy['cancellation.fee_refund'] ?? ''}';
  final feeBack = feeRule == 'always' || (percent >= 100 && feeRule == 'full_refund_only');
  final venue = (n((price['venue'] as Map?)?['total']) * percent / 100).round();
  final fee = feeBack ? n((price['fee'] as Map?)?['total']).round() : 0;
  return venue + fee;
}

/// Body of the cancel confirmation, or null when the venue does not let players cancel (the server refuses too).
String? cancelTermsBody(Map<String, dynamic> booking, {DateTime? now}) {
  final policy = bookingPolicy(booking);
  if (policy != null && policy['cancellation.enabled'] != true) return null;
  if (paysAtVenue(booking)) return tr('Nothing has been paid yet, so there is no refund.');
  if (policy == null) {
    final unpaid = '${booking['payment_status'] ?? ''}' == 'pending' && '${booking['payment_id'] ?? ''}'.isEmpty;
    return unpaid ? tr('Nothing has been paid yet, so there is no refund.') : tr('Any refund is reviewed after you cancel.');
  }
  final back = cancelRefundPaise(booking, now: now);
  final headline = back == null
      ? null
      : back > 0
          ? trf('If you cancel now, {0} comes back to you.', [rupees(back / 100)])
          : tr('If you cancel now, nothing is refunded.');
  return [
    ?headline,
    if (headline != null) '',
    tr('Refunds follow the terms you accepted:'),
    ...PaymentService.refundTermLines(policy),
  ].join('\n');
}

/// "Paid ₹1,200", "Pay ₹1,200 at the venue", "Payment pending".
/// Pay-at-venue rows are stored with payment_status "paid", so collection_method decides first.
String bookingPaymentLine(Map<String, dynamic> booking) {
  final amount = rupees(booking['total_price']);
  if (paysAtVenue(booking)) return amount.isEmpty ? tr('Pay at the venue') : trf('Pay {0} at the venue', [amount]);
  final status = '${booking['payment_status'] ?? 'paid'}';
  if (status == 'paid' || status == 'demo') return amount.isEmpty ? tr('Paid') : trf('Paid {0}', [amount]);
  return amount.isEmpty ? tr('Payment pending') : trf('{0} · payment pending', [amount]);
}

String _clock(String raw) {
  final match = RegExp(r'(\d{2}):(\d{2})').firstMatch(raw);
  if (match == null) return raw;
  var hour = int.parse(match.group(1)!);
  final minute = match.group(2)!;
  final suffix = hour >= 12 ? 'PM' : 'AM';
  hour = hour % 12;
  if (hour == 0) hour = 12;
  return '$hour:$minute $suffix';
}

String _day(String raw) {
  final match = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(raw);
  if (match == null) return raw;
  final months = [tr('Jan'), tr('Feb'), tr('Mar'), tr('Apr'), tr('May'), tr('Jun'), tr('Jul'), tr('Aug'), tr('Sep'), tr('Oct'), tr('Nov'), tr('Dec')];
  final month = int.tryParse(match.group(2)!) ?? 1;
  final day = int.tryParse(match.group(3)!) ?? 1;
  return '$day ${months[month - 1]} ${match.group(1)}';
}

BookingTicket ticketFromBooking(Map<String, dynamic> booking) {
  final start = '${booking['start_time'] ?? ''}';
  final end = '${booking['end_time'] ?? ''}';
  final amount = booking['total_price'] ?? booking['amount'];
  final space = '${booking['space_name'] ?? booking['sub_court_name'] ?? ''}'.trim();
  return BookingTicket(
    id: int.tryParse('${booking['id']}') ?? 0,
    venue: '${booking['court_name'] ?? 'Venue'}',
    place: '${booking['court_location'] ?? booking['location'] ?? ''}'.trim(),
    date: _day(start.isNotEmpty ? start : '${booking['date'] ?? ''}'),
    time: end.isEmpty ? _clock(start) : '${_clock(start)} – ${_clock(end)}',
    space: space,
    amount: amount == null || '$amount'.isEmpty ? '' : rupees(amount),
    status: '${booking['status'] ?? 'confirmed'}',
  );
}

/// Rounded-up share per player, or null when there is no price or nobody yet.
/// Ways to split the cost: the people in (plus open spots), or the split the
/// player picked while booking when that is larger.
int squadSplitWays(int inGame, int? planned) => planned != null && planned > inGame ? planned : inGame;

int? perHeadRupees(Object? totalPrice, int players) {
  final total = num.tryParse('${totalPrice ?? ''}') ?? 0;
  if (total <= 0 || players <= 0) return null;
  return (total / players).ceil();
}

/// WhatsApp invite for the squad: venue, time, share, map and join links.
String squadInviteText(BookingTicket t, {required int players, int? perHead, Object? courtId, int open = 0, String? payLink}) {
  final where = [t.venue, t.place].where((s) => s.isNotEmpty).join(', ');
  final map = Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': where});
  return [
    trf('Game on: {0}{1}', [t.venue, t.space.isNotEmpty ? ' (${t.space})' : '']),
    '${t.date} · ${t.time}',
    [
      '$players in${open > 0 ? ', $open spot${open == 1 ? '' : 's'} open' : ''}',
      if (perHead != null) '₹$perHead each',
    ].join(' · '),
    trf('Map: {0}', [map]),
    if (payLink != null && perHead != null) trf('Pay me ₹{0} on UPI: {1}', [perHead, payLink]),
    if (courtId != null) 'Join on KoCourt: https://www.kocourt.com/courts/$courtId',
  ].join('\n');
}

/// Default text for an opt-in game recap post (the player edits it before posting).
String recapText(BookingTicket t, {required int players, int? minutes}) {
  final parts = [
    trf('Played at {0}{1}', [t.venue, t.space.isNotEmpty ? ' (${t.space})' : '']),
    if (minutes != null && minutes > 0) '$minutes min',
    if (players > 1) trf('squad of {0}', [players]),
  ];
  return trf('{0}. Good game!', [parts.join(' · ')]);
}

/// True for a UPI ID like "arjun@okaxis" or "98765.43210@ybl".
bool isUpiId(String value) => RegExp(r'^[A-Za-z0-9.\-_]{2,256}@[A-Za-z]{2,64}$').hasMatch(value.trim());

/// UPI "pay me" link for the booker's share, or null without a valid UPI ID or amount.
String? upiPayLink(String? upiId, {required String payee, int? amount}) {
  if (upiId == null || !isUpiId(upiId) || amount == null || amount <= 0) return null;
  return Uri(scheme: 'upi', host: 'pay', queryParameters: {
    'pa': upiId.trim(),
    'pn': payee.trim().isEmpty ? tr('KoCourt player') : payee.trim(),
    'am': '$amount',
    'cu': 'INR',
    'tn': tr('KoCourt game share'),
  }).toString();
}
