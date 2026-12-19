import 'package:flutter/material.dart' show DateUtils;
import 'package:kocourt_shared/kocourt_shared.dart';

/// Owner list of peak-hour members. Phone numbers are dropped.
List<Map<String, dynamic>> memberRows(Object? data) {
  if (data is! Map) return const [];
  final rows = data['members'];
  if (rows is! List) return const [];
  return [
    for (final row in rows)
      if (row is Map)
        {
          'id': row['id'],
          'user_name': row['user_name'],
          'plan_name': row['plan_name'],
          'end_date': row['end_date'],
          'status': row['status'],
          'slot_type': row['slot_type'],
          'visits_this_month': row['visits_this_month'],
          'last_visit': row['last_visit'],
          'frozen_from': row['frozen_from'],
          'frozen_until': row['frozen_until'],
        },
  ];
}

/// "Ends Wed 26 Nov · 12 visits this month · last in 3d" (or "no visits yet").
String memberVisitLine(Map<String, dynamic> m, {DateTime? now}) {
  final ends = DateTime.tryParse('${m['end_date'] ?? ''}');
  final visits = int.tryParse('${m['visits_this_month'] ?? ''}');
  final last = '${m['last_visit'] ?? ''}';
  final frozen = memberFrozenUntil(m, now: now);
  return [
    if (frozen != null) 'Frozen until ${friendlyDay(frozen, now: now)}',
    if (ends != null) 'Ends ${friendlyDay(ends, now: now)}',
    if (visits != null) '$visits ${visits == 1 ? 'visit' : 'visits'} this month',
    if (last.isEmpty) 'no visits yet' else _lastVisit(timeAgo(last, now: now)),
  ].join(' · ');
}

/// Members list filters at the desk.
enum MemberFilter { all, endingSoon, goingQuiet, frozen }

const memberFilterLabels = {
  MemberFilter.all: 'All',
  MemberFilter.endingSoon: 'Ending soon',
  MemberFilter.goingQuiet: 'Going quiet',
  MemberFilter.frozen: 'Frozen',
};

/// The last frozen day when the membership is frozen today, else null.
DateTime? memberFrozenUntil(Map<String, dynamic> m, {DateTime? now}) =>
    frozenUntil(m['frozen_from'], m['frozen_until'], now: now);

/// Ending soon: 7 days or fewer left. Going quiet: no visit for 14 days (counted from the start if never), not frozen.
bool memberMatches(Map<String, dynamic> m, MemberFilter filter, {DateTime? now}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  switch (filter) {
    case MemberFilter.all:
      return true;
    case MemberFilter.frozen:
      return memberFrozenUntil(m, now: now) != null;
    case MemberFilter.endingSoon:
      final ends = DateTime.tryParse('${m['end_date'] ?? ''}');
      return ends != null && !DateUtils.dateOnly(ends).isBefore(today) && DateUtils.dateOnly(ends).difference(today).inDays < 7;
    case MemberFilter.goingQuiet:
      if (memberFrozenUntil(m, now: now) != null) return false;
      // A member who has not visited yet is measured from the day the membership started,
      // so someone who joined today is not "going quiet".
      final last = DateTime.tryParse('${m['last_visit'] ?? ''}'.replaceFirst(' ', 'T')) ??
          DateTime.tryParse('${m['start_date'] ?? ''}');
      return last == null || today.difference(DateUtils.dateOnly(last)).inDays >= 14;
  }
}

/// "3d" reads "last visit 3d ago"; an older date reads "last visit Wed 19 Nov".
String _lastVisit(String ago) => RegExp(r'^\d+[mhd]$').hasMatch(ago) ? 'last visit $ago ago' : 'last visit $ago';

String membershipSlotLabel(Object? slot) {
  switch (slot?.toString()) {
    case 'morning':
      return 'Morning peak';
    case 'evening':
      return 'Evening peak';
    case 'full_day':
      return 'Full day';
    case 'unlimited':
      return 'All peak hours';
    default:
      return 'Peak hours';
  }
}

/// What a member still owes from the ledger import, in rupees. 0 when nothing.
double memberOwes(Map<String, dynamic> m) => double.tryParse('${m['owes'] ?? 0}') ?? 0;

/// A name-only member brought over from the ledger: no phone, cannot sign in.
bool memberNoPhone(Map<String, dynamic> m) => m['no_phone'] == true || m['no_phone'] == 1 || m['no_phone'] == '1';

/// "500" for 500.0, "499.50" otherwise.
String rupeeInput(double value) => value == value.roundToDouble() ? value.round().toString() : value.toStringAsFixed(2);

/// Body for POST /courts/{id}/members/{user}/collect-due.
Map<String, dynamic> collectDueBody(String amount, String method) => {
      'amount': double.tryParse(amount.replaceAll(',', '').replaceAll('₹', '').trim()) ?? 0,
      'method': method == 'external_upi' ? 'external_upi' : 'cash',
    };
