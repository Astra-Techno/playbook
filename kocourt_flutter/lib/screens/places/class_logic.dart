// Classes (tuition, music, dance, abacus…) in the customer app: batches on a business's page,
// joining one for a student, and the student's class page. Plain logic, no widgets, so it is
// unit-tested. Replies come from backend/src/ClassBatch.php; see docs/services/CLASSES.md.

import 'package:kocourt_shared/kocourt_shared.dart' show rupees, friendlyDay, clockRange;
import 'package:flutter/material.dart' show IconData, Icons;
import '../../core/lang.dart';

/// Class kinds. Must match the class kinds in backend/src/BusinessCategory.php.
const classKinds = {'tuition', 'abacus', 'spoken_english', 'bharatanatyam', 'carnatic_music', 'silambam', //
  'fitness_gym', 'yoga_class', 'martial_arts', 'dance_class', 'music_lessons', 'drawing_class', 'chess_class', 'computer_course', 'exam_coaching', 'driving_school',
};

bool isClassBusiness(Object? category) => classKinds.contains('$category');

/// The bookable class kinds of GET /places/categories.
List<Map<String, dynamic>> classKindsOf(Object? reply) {
  final list = reply is Map ? reply['categories'] : null;
  return [
    for (final c in (list is List ? list : const []))
      if (c is Map && c['model'] == 'class' && c['bookable'] == true) Map<String, dynamic>.from(c),
  ];
}

/// A plain icon for a class with no photo yet.
IconData classIcon(Object? kind) => switch ('$kind') {
  'bharatanatyam' => Icons.self_improvement_rounded,
  'carnatic_music' => Icons.music_note_rounded,
  'silambam' => Icons.sports_martial_arts_rounded,
  'abacus' => Icons.calculate_outlined,
  'spoken_english' => Icons.record_voice_over_outlined,
  'fitness_gym' => Icons.fitness_center_rounded,
  'yoga_class' => Icons.self_improvement_rounded,
  'martial_arts' => Icons.sports_martial_arts_rounded,
  'dance_class' => Icons.nightlife_rounded,
  'music_lessons' => Icons.piano_outlined,
  'drawing_class' => Icons.palette_outlined,
  'chess_class' => Icons.extension_outlined,
  'computer_course' => Icons.computer_rounded,
  'exam_coaching' => Icons.menu_book_rounded,
  'driving_school' => Icons.directions_car_outlined,
  _ => Icons.school_outlined,
};

/// The batches of a business page reply (its `class` part) that take students now.
List<Map<String, dynamic>> openBatches(Object? page) {
  final part = page is Map ? page['class'] : null;
  final list = part is Map ? part['batches'] : null;
  return [
    for (final b in (list is List ? list : const []))
      if (b is Map && b['status'] == 'open') Map<String, dynamic>.from(b),
  ];
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// "12 seats left", "1 seat left" or "Full".
String seatsLeft(Map b) {
  final left = _int(b['left']);
  return left <= 0 ? tr('Full') : (left == 1 ? tr('1 seat left') : trf('{0} seats left', [left]));
}

/// "Class 10, state board · At the class · 12 seats left".
String batchFacts(Map b) =>
    [if ('${b['for_whom'] ?? ''}'.trim().isNotEmpty) '${b['for_whom']}'.trim(), b['mode'] == 'online' ? tr('Online') : tr('At the class'), seatsLeft(b)].join(' · ');

/// "₹1,300 a month", or "Free" for a fee of nothing.
String monthlyFee(Object? fee) => (fee is num ? fee : num.tryParse('${fee ?? ''}') ?? 0) <= 0 ? tr('Free') : '${rupees(fee)} a month';

/// The list card's price: "From ₹800 a month".
String? classFromPrice(Object? fee) {
  final n = fee is num ? fee : num.tryParse('${fee ?? ''}');
  if (n == null) return null;
  return n <= 0 ? tr('Free classes') : trf('From {0} a month', [rupees(n)]);
}

/// The list card's seats line: "2 batches with seats", or "All batches full".
String classSeatsLine(Map place) {
  final batches = _int(place['batches']);
  final withSeats = _int(place['with_seats']);
  if (batches == 0) return '';
  if (withSeats == 0) return tr('All batches full');
  return withSeats == 1 ? tr('1 batch with seats') : trf('{0} batches with seats', [withSeats]);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// When the first fee is due if the student joins [today]: today, or the batch's start date
/// if it starts later. Later fees fall on the same day each month (the 28th at the latest).
DateTime firstFeeDay(Map b, {DateTime? today}) {
  final t = _day(today ?? DateTime.now());
  final start = DateTime.tryParse('${b['starts_on'] ?? ''}');
  return start != null && _day(start).isAfter(t) ? _day(start) : t;
}

String _ordinal(int n) {
  if (n >= 11 && n <= 13) return '${n}th';
  return '$n${switch (n % 10) {
    1 => 'st',
    2 => 'nd',
    3 => 'rd',
    _ => 'th',
  }}';
}

/// What the join sheet says about paying: "Pay ₹1,300 at the class today, then on the 25th
/// of each month."
String joinFeeLine(Map b, {DateTime? today}) {
  final fee = b['fee'] is num ? b['fee'] as num : num.tryParse('${b['fee'] ?? ''}') ?? 0;
  if (fee <= 0) return tr('There is no fee for this batch.');
  if (b['course'] is Map) return trf('Pay {0} at the class, once, for {1} classes.', [rupees(fee), '${(b['course'] as Map)['sessions']}']);
  final t = _day(today ?? DateTime.now());
  final first = firstFeeDay(b, today: t);
  final when = first == t ? tr('today') : trf('on {0}', [trDay(first, now: t)]);
  final day = first.day > 28 ? 28 : first.day;
  return trf('Pay {0} at the class {1}, then on the {2} of each month.', [rupees(fee), when, _ordinal(day)]);
}

/// The body for POST /batches/:id/join, or what is wrong with it.
({Map<String, dynamic>? body, String? error}) joinBody({required String student, required String age, int plan = 1}) {
  final s = student.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.length < 2 || s.length > 60) return (body: null, error: "Enter the student's name");
  final a = age.trim();
  final n = a.isEmpty ? null : int.tryParse(a);
  if (a.isNotEmpty && (n == null || n < 2 || n > 99)) return (body: null, error: tr('Age: 2 to 99, or leave it out'));
  return (body: {'student_name': s, 'student_age': n, if (plan > 1) 'plan_months': plan}, error: null);
}

DateTime? _at(Object? v) => DateTime.tryParse('${v ?? ''}'.replaceFirst(' ', 'T'));

/// The next class of a batch or a student: "Mon 28 Dec, 5–6 PM".
String nextClassLine(Map row, {DateTime? now}) {
  final next = row['next'] is Map ? row['next'] as Map : const {};
  final start = _at(next['start']), end = _at(next['end']);
  if (start == null || end == null) return '';
  return '${trDay(start, now: now)}, ${clockRange(start, end)}';
}

/// "today" and "tomorrow" in the middle of a line; other days as they are ("Sun 10 Jan").
String dayInLine(DateTime d, {DateTime? now}) {
  if (inTamil) return trDay(d, now: now);
  final w = friendlyDay(d, now: now);
  return w == 'Today' || w == 'Tomorrow' ? w.toLowerCase() : w;
}

/// A student's fee in words, for the class page and Bookings.
String feeLine(Map s, {DateTime? now}) {
  final due = DateTime.tryParse('${s['due_on'] ?? ''}');
  final on = due == null ? '' : dayInLine(due, now: now);
  return switch ('${s['fee_state']}') {
    'paid' => due == null ? tr('Fee paid') : trf('Fee paid until {0}', [on]),
    'first' => trf('First fee {0} due {1}', [rupees(payFee(s)), on]),
    'due' => trf('Fee {0} due {1}', [rupees(payFee(s)), on]),
    'overdue' => trf('Fee {0} overdue since {1}', [rupees(payFee(s)), on]),
    _ => '',
  };
}

/// A student's place in a class, as a badge: In the batch / Fee due / Left / Removed.
String classState(Map s) => switch ('${s['state']}') {
  'left' => tr('Left'),
  'removed' => tr('Removed'),
  'finished' => tr('Finished'),
  _ => switch ('${s['fee_state']}') {
    'due' => tr('Fee due'),
    'overdue' => tr('Fee overdue'),
    _ => tr('In the batch'),
  },
};

/// The students of GET /classes/mine as Bookings rows: active ones with their next class (so
/// they sort with the other upcoming bookings), the rest in the past.
List<Map<String, dynamic>> classRows(Object? reply) {
  Map<String, dynamic> row(Map s, bool active) {
    final next = s['next'] is Map ? s['next'] as Map : const {};
    return {
      'kind': 'class',
      'class': Map<String, dynamic>.from(s),
      'status': active ? 'confirmed' : 'cancelled',
      'start_time': active ? (next['start'] ?? '') : '${s['joined_on'] ?? ''} 00:00:00',
      'end_time': active ? (next['end'] ?? '') : '${s['joined_on'] ?? ''} 00:00:00',
    };
  }

  final r = reply is Map ? reply : const {};
  return [
    for (final s in (r['active'] as List? ?? const []))
      if (s is Map) row(s, true),
    // A booked trial: a class card too, with its day as the next class.
    for (final t in (r['trials'] as List? ?? const []))
      if (t is Map)
        {
          'kind': 'class',
          'class': {...Map<String, dynamic>.from(t), 'trial': true, 'student': t['name'], 'state': 'active', 'next': {'start': t['start'], 'end': t['end']}},
          'status': 'confirmed',
          'start_time': t['start'] ?? '',
          'end_time': t['end'] ?? '',
        },
    for (final s in (r['past'] as List? ?? const []))
      if (s is Map) row(s, false),
  ];
}

bool isClassRow(Map row) => row['kind'] == 'class' && row['class'] is Map;

// ── Gym plans by months, freezing and trials ─────────────────────────────

/// What one payment is: the plan's price for 3, 6 or 12 months, or the monthly fee.
num payFee(Map s) {
  final months = (s['plan_months'] as num?)?.toInt() ?? 1;
  final plan = num.tryParse('${s['plan_fee'] ?? ''}');
  return months > 1 && plan != null ? plan : (num.tryParse('${s['fee'] ?? ''}') ?? 0);
}

/// A batch's longer plans: [{months, fee, per_month}].
List<Map<String, dynamic>> plansOf(Map b) => [
  for (final p in (b['plans'] as List? ?? const []))
    if (p is Map) Map<String, dynamic>.from(p),
];

/// "3 months ₹3,300 (₹1,100 a month)".
String planLine(Map p) => trf('{0} months {1} ({2} a month)', ['${p['months']}', rupees(p['fee']), rupees(p['per_month'])]);

/// What the join sheet says on a plan: "Pay ₹3,300 at the class today, for 3 months."
String planFeeLine(Map p) => trf('Pay {0} at the class, for {1} months.', [rupees(p['fee']), '${p['months']}']);

/// "Trial ₹100", "Free trial", or '' when the batch has none.
String trialLine(Map b) {
  final t = b['trial'];
  if (t is! Map) return '';
  final fee = num.tryParse('${t['fee'] ?? 0}') ?? 0;
  return fee > 0 ? trf('Trial {0}', [rupees(fee)]) : tr('Free trial');
}

/// The days a trial can be booked on.
List<DateTime> trialDays(Map b) => [
  for (final d in (b['trial_days'] as List? ?? const []))
    if (DateTime.tryParse('$d') != null) DateTime.parse('$d'),
];

/// The body for POST /batches/:id/trial, or what is wrong.
({Map<String, dynamic>? body, String? error}) trialBody({required DateTime? day, required String name}) {
  if (day == null) return (body: null, error: tr('Choose a day'));
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (n.length < 2 || n.length > 60) return (body: null, error: tr('Enter the name of who is coming'));
  final ymd = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
  return (body: {'date': ymd, 'name': n}, error: null);
}

/// "Frozen until 25 Jan", or '' when not frozen.
String frozenLine(Map s) {
  final f = s['freeze'];
  final until = f is Map ? DateTime.tryParse('${f['until'] ?? ''}') : null;
  if (until == null) return '';
  final from = DateTime.tryParse('${(f as Map)['from'] ?? ''}');
  return f['on'] == true || from == null ? trf('Frozen until {0}', [trDay(until)]) : trf('Frozen {0} to {1}', [trDay(from), trDay(until)]);
}

/// The freeze body {from, days}, or what is wrong: [left] days are allowed.
({Map<String, dynamic>? body, String? error}) freezeBody({required DateTime from, required int days, required int left}) {
  if (days < 1 || days > left) return (body: null, error: trf('Freeze for 1 to {0} days', ['$left']));
  final ymd = '${from.year}-${from.month.toString().padLeft(2, '0')}-${from.day.toString().padLeft(2, '0')}';
  return (body: {'from': ymd, 'days': days}, error: null);
}

// ── Courses of a set number of classes (ClassCourse) ─────────────────────

/// A batch's price: "₹4,500 for 15 classes" for a course, else "₹1,300 a month".
String batchFee(Map b) {
  final c = b['course'];
  if (c is! Map) return monthlyFee(b['fee']);
  final fee = b['fee'] is num ? b['fee'] as num : num.tryParse('${b['fee'] ?? ''}') ?? 0;
  return fee <= 0 ? trf('{0} classes, free', ['${c['sessions']}']) : trf('{0} for {1} classes', [rupees(fee), '${c['sessions']}']);
}

/// What a course includes ("LLR included"), or ''.
String courseNote(Map b) => b['course'] is Map ? '${(b['course'] as Map)['note'] ?? ''}'.trim() : '';

/// A student's course: "4 of 15 classes done · 11 left", "Finished: all 15 classes", or ''.
String courseProgress(Map s) {
  final c = s['course'];
  if (c is! Map) return '';
  if (s['state'] == 'finished') return trf('Finished: all {0} classes', ['${c['sessions']}']);
  return trf('{0} of {1} classes done · {2} left', ['${c['done']}', '${c['sessions']}', '${c['left']}']);
}

