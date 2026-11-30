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
