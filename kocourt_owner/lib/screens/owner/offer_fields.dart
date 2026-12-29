// The business app's offers (docs/offers/OFFERS.md): what the owner picks, the body the
// server takes, and the preview customers will see. The server checks everything again.
import 'owner_copy.dart';

const offerKinds = ['percent', 'flat', 'nth_free', 'first_visit'];
const offerAudiences = ['everyone', 'new', 'code'];
const weekDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String offerKindLabel(String kind) => switch (kind) {
      'percent' => ot('% off'),
      'flat' => ot('₹ off'),
      'nth_free' => ot('Every Nth free'),
      _ => ot('First visit'),
    };

String offerAudienceLabel(String audience) => switch (audience) {
      'new' => ot('New customers'),
      'code' => ot('With a code'),
      _ => ot('Everyone'),
    };

String ordinal(int n) {
  if ([11, 12, 13].contains(n % 100)) return '${n}th';
  return '$n${['th', 'st', 'nd', 'rd'].elementAtOrNull(n % 10) ?? 'th'}';
}

/// "5 PM", "12 AM" for an hour of the day (0–24).
String hourLabel(int hour) {
  final h = hour % 24;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12 ${h < 12 ? 'AM' : 'PM'}';
}

/// "Mon–Fri", "Sat–Sun", "Mon, Wed", or empty for every day.
String daysLabel(String days) {
  if (days == '1111111') return '';
  if (days == '1111100') return ot('Mon–Fri');
  if (days == '0000011') return ot('Sat–Sun');
  return [for (var i = 0; i < 7; i++) if (days[i] == '1') ot(weekDays[i])].join(', ');
}

/// What the owner is setting up.
class OfferDraft {
  String kind = 'percent';
  int value = 20;
  int? maxOff = 100;
  String days = '1111111';
  int? fromHour;
  int? toHour;
  String? endsOn;
  String audience = 'everyone';
  String code = '';

  String get effectiveAudience => kind == 'first_visit' ? 'new' : audience;

  /// A message for what is wrong, or null when it can be sent.
  String? problem() {
    final (lo, hi) = switch (kind) { 'percent' => (1, 90), 'nth_free' => (2, 20), _ => (10, 5000) };
    if (value < lo || value > hi) {
      return switch (kind) {
        'percent' => ot('Percent off must be 1 to 90'),
        'nth_free' => ot('Every Nth game free: N must be 2 to 20'),
        _ => ot('Rupees off must be ₹10 to ₹5,000'),
      };
    }
    if (days == '0000000') return ot('Pick at least one day');
    if ((fromHour == null) != (toHour == null)) return ot('Pick both a start and an end time');
    if (fromHour != null && toHour! <= fromHour!) return ot('The end time must be after the start time');
    if (effectiveAudience == 'code' && !RegExp(r'^[A-Z0-9]{4,20}$').hasMatch(code.trim().toUpperCase())) {
      return ot('A code is 4 to 20 letters and numbers');
    }
    return null;
  }

  Map<String, dynamic> body() => {
        'kind': kind,
        'value': value,
        if (kind == 'percent' && maxOff != null) 'max_off': maxOff,
        'days': days,
        'start_minute': fromHour == null ? null : fromHour! * 60,
        'end_minute': toHour == null ? null : toHour! * 60,
        if (endsOn != null) 'ends_on': endsOn,
        'audience': effectiveAudience,
        if (effectiveAudience == 'code') 'code': code.trim().toUpperCase(),
      };

  /// The coupon's badge, title and line, as customers will see them.
  String get badge => switch (kind) {
        'percent' => '$value% ${ot('OFF')}',
        'flat' => '₹$value ${ot('OFF')}',
        'nth_free' => ot('STAMP'),
        _ => ot('NEW'),
      };

  String get title => switch (kind) {
        'percent' => otf('{0}% off', [value]),
        'flat' => otf('₹{0} off', [value]),
        'nth_free' => otf('{0} game free', [ordinal(value)]),
        _ => otf('₹{0} off your first visit', [value]),
      };

  String get line {
    final parts = <String>[];
    final d = daysLabel(days);
    final t = fromHour == null ? '' : '${hourLabel(fromHour!)}–${hourLabel(toHour!)}';
    final when = [d, t].where((s) => s.isNotEmpty).join(', ');
    if (when.isNotEmpty) parts.add(when);
    if (kind == 'percent' && maxOff != null) parts.add(otf('Up to ₹{0}', [maxOff!]));
    if (kind == 'nth_free') parts.add(otf('{0} games, then one free', [value - 1]));
    if (effectiveAudience == 'new' && kind != 'first_visit') parts.add(ot('New customers'));
    if (effectiveAudience == 'code') parts.add(ot('With a code'));
    if (endsOn != null) parts.add(otf('Till {0}', [endsOn!]));
    return parts.join(' · ');
  }
}

/// "Last month 62 bookings were in these hours: about ₹4,960 off at full use."
String estimateLine(Map? e) {
  if (e == null) return '';
  final n = (e['bookings'] as num?)?.toInt() ?? 0;
  if (n == 0) return ot('No bookings in these hours in the last 30 days.');
  final off = ((e['off'] as num?)?.toInt() ?? 0).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return otf('In the last 30 days, {0} bookings were in these hours: about ₹{1} off if every one used it.', [n, off]);
}
