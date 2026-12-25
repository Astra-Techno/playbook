import 'package:flutter/material.dart' show DateUtils;

import 'player_copy.dart' show tr;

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
  if (memberSlotType == null) return tr('Peak hours ({0} and {1}) are for members of this venue.', [morning, evening]);
  final am = membershipCovers(memberSlotType, 'morning'), pm = membershipCovers(memberSlotType, 'evening');
  if (am && pm) return tr('Your membership covers peak hours ({0} and {1}).', [morning, evening]);
  if (am) return tr('Your membership covers the morning peak ({0}). The evening peak ({1}) needs an evening plan.', [morning, evening]);
  if (pm) return tr('Your membership covers the evening peak ({0}). The morning peak ({1}) needs a morning plan.', [evening, morning]);
  return tr('Peak hours ({0} and {1}) are for members of this venue.', [morning, evening]);
}
