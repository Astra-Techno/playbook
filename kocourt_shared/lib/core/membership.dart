import 'package:flutter/material.dart' show DateUtils;

/// The last frozen day when a membership is paused today (frozen_from..frozen_until), else null.
/// Both apps use this so the Owner desk and the player's card always agree.
DateTime? frozenUntil(Object? from, Object? until, {DateTime? now}) {
  final start = DateTime.tryParse('${from ?? ''}');
  final end = DateTime.tryParse('${until ?? ''}');
  if (start == null || end == null) return null;
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  return !today.isBefore(DateUtils.dateOnly(start)) && !today.isAfter(DateUtils.dateOnly(end)) ? end : null;
}

/// Mirrors the backend's Subscription::coversSlot: whether a membership opens this peak band.
bool membershipCovers(Object? slotType, String band) {
  final type = '${slotType ?? ''}';
  return type == 'full_day' || type == 'unlimited' || type == band;
}

/// The venue-page line about members-only peak hours, or null when peak hours are open to everyone.
/// [morning] and [evening] are the peak bands as labels, like "5–9 AM".
String? peakAccessNote({required bool membersOnly, required String morning, required String evening, Object? memberSlotType}) {
  if (!membersOnly) return null;
  if (memberSlotType == null) return 'Peak hours ($morning and $evening) are for members of this venue.';
  final am = membershipCovers(memberSlotType, 'morning'), pm = membershipCovers(memberSlotType, 'evening');
  if (am && pm) return 'Your membership covers peak hours ($morning and $evening).';
  if (am) return 'Your membership covers the morning peak ($morning). The evening peak ($evening) needs an evening plan.';
  if (pm) return 'Your membership covers the evening peak ($evening). The morning peak ($morning) needs a morning plan.';
  return 'Peak hours ($morning and $evening) are for members of this venue.';
}
