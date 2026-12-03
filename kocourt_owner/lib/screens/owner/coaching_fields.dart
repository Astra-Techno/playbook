import 'package:kocourt_shared/kocourt_shared.dart';

/// A venue coaching class. The instructor is a name. Court time is closed by the server.
List<Map<String, dynamic>> coachingRows(Object? data) {
  if (data is! Map) return const [];
  final rows = data['sessions'];
  if (rows is! List) return const [];
  return [
    for (final row in rows)
      if (row is Map)
        {
          'id': row['id'],
          'title': row['title'],
          'instructor_name': row['instructor_name'],
          'capacity': row['capacity'],
          'start_time': row['start_time'],
          'end_time': row['end_time'],
          'status': row['status'],
          'fee': row['fee'],
          'enrollments': [
            for (final player in (row['enrollments'] is List ? row['enrollments'] as List : const []))
              if (player is Map)
                {
                  'id': player['id'],
                  'display_name': player['display_name'],
                  'attendance': player['attendance'],
                  'state': player['state'],
                  'fee_amount': player['fee_amount'],
                  'paid_method': player['paid_method'],
                },
          ],
        },
  ];
}

final _classClock = RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$');

Map<String, dynamic>? coachingBody({
  required String title,
  required String instructor,
  required String capacity,
  required String start,
  required String end,
  String fee = '',
}) {
  final name = title.trim();
  final feeText = fee.trim();
  final amount = feeText.isEmpty ? 0.0 : double.tryParse(feeText);
  if (amount == null || amount < 0) return null;
  final coach = instructor.trim();
  final seats = int.tryParse(capacity.trim());
  final startTrim = start.trim();
  final endTrim = end.trim();
  if (name.isEmpty || name.length > 120 || coach.isEmpty || coach.length > 80) return null;
  if (seats == null || seats < 1 || seats > 200) return null;
  if (!_classClock.hasMatch(startTrim) || !_classClock.hasMatch(endTrim) || endTrim.compareTo(startTrim) <= 0) return null;
  return {
    'title': name,
    'instructor_name': coach,
    'capacity': seats,
    'start_time': startTrim,
    'end_time': endTrim,
    'fee': amount,
  };
}

/// "Paid · cash", "₹300 due", or null for a free class.
String? classFeeLabel(Map player) {
  final fee = double.tryParse('${player['fee_amount'] ?? 0}') ?? 0;
  if (fee <= 0) return null;
  final method = '${player['paid_method'] ?? ''}';
  if (method == 'cash') return 'Paid · cash';
  if (method == 'external_upi') return 'Paid · UPI';
  return '${rupees(fee)} due';
}

Map<String, String>? enrollmentBody(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty || trimmed.length > 80) return null;
  return {'display_name': trimmed};
}

Map<String, String>? attendanceBody(String mark) {
  if (mark != 'present' && mark != 'absent') return null;
  return {'attendance': mark};
}

/// "Scheduled · Ada · 1 of 8 · ₹300 · Tue 1 Dec · 6–7 AM"
String coachingLine(Map<String, dynamic> row, {DateTime? now}) {
  final seats = int.tryParse('${row['capacity']}') ?? 0;
  final players = row['enrollments'] is List ? (row['enrollments'] as List).length : 0;
  final status = row['status'] == 'cancelled' ? 'Cancelled' : 'Scheduled';
  final fee = double.tryParse('${row['fee'] ?? 0}') ?? 0;
  final start = DateTime.tryParse('${row['start_time']}');
  final when = start == null ? '${row['start_time']}' : '${friendlyDay(start, now: now)} · ${clockRange(row['start_time'], row['end_time'])}';
  return '$status · ${row['instructor_name']} · $players of $seats · ${fee > 0 ? '${rupees(fee)} · ' : ''}$when';
}
