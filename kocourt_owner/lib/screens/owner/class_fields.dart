// Classes (tuition, music, dance, abacus…): the owner's batches, students and fees.
// Plain logic, no widgets, so it is unit-tested. See docs/services/CLASSES.md.

/// Class kinds. Must match the class kinds in backend/src/BusinessCategory.php.
const classKinds = {'tuition', 'abacus', 'spoken_english', 'bharatanatyam', 'carnatic_music', 'silambam', //
  'fitness_gym', 'yoga_class', 'martial_arts', 'dance_class', 'music_lessons', 'drawing_class', 'chess_class', 'computer_course', 'exam_coaching', 'driving_school',
};

bool isClassBusiness(Object? category) => classKinds.contains('$category');

/// The kinds of class, from the setup reply: bookable ones only.
List<Map<String, dynamic>> classCategories(Object? setup) {
  final list = setup is Map ? setup['categories'] : null;
  if (list is! List) return const [];
  return [
    for (final c in list)
      if (c is Map && c['model'] == 'class' && c['bookable'] == true) Map<String, dynamic>.from(c),
  ];
}

/// Monday = 1 to Sunday = 7, as the server counts.
const classDayNames = {1: 'Mon', 2: 'Tue', 3: 'Wed', 4: 'Thu', 5: 'Fri', 6: 'Sat', 7: 'Sun'};

/// The rows of a reply's list under [key].
List<Map<String, dynamic>> rowsOf(Object? reply, String key) {
  final list = reply is Map ? reply[key] : null;
  return [
    for (final r in (list is List ? list : const []))
      if (r is Map) Map<String, dynamic>.from(r),
  ];
}

int? _int(String v) => int.tryParse(v.replaceAll(',', '').trim());

int _minutes(String hhmm) {
  final p = hhmm.split(':');
  return (int.tryParse(p.first) ?? 0) * 60 + (int.tryParse(p.length > 1 ? p[1] : '') ?? 0);
}

/// The body for POST /places/:id/batches (a new batch) or POST /batches/:id (a change), or
/// the first thing wrong with it, in the server's words.
({Map<String, dynamic>? body, String? error}) batchBody({
  required String name,
  required String forWhom,
  required Set<int> weekdays,
  required String? start,
  required String? end,
  required String seats,
  required String fee,
  required String mode,
  String? startsOn,
  bool open = true,
}) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (n.length < 2 || n.length > 60) return (body: null, error: 'Name the batch, like "Class 10 Maths" or "Beginners"');
  if (weekdays.isEmpty) return (body: null, error: 'Choose the days the batch meets');
  if (start == null || end == null) return (body: null, error: 'Give the start and end time');
  final length = _minutes(end) - _minutes(start);
  if (length < 15) return (body: null, error: 'The class must end after it starts');
  if (length > 360) return (body: null, error: 'A class can be up to 6 hours');
  final s = _int(seats);
  if (s == null || s < 1 || s > 200) return (body: null, error: 'Seats: 1 to 200');
  final f = _int(fee);
  if (f == null || f < 0 || f > 100000) return (body: null, error: 'The monthly fee in rupees: 0 to 100,000');
  return (
    body: {
      'name': n,
      'for_whom': forWhom.trim(),
      'weekdays': weekdays.toList()..sort(),
      'start_time': start,
      'end_time': end,
      'seats': s,
      'fee': f,
      'mode': mode,
      'starts_on': startsOn,
      'status': open ? 'open' : 'closed',
    },
    error: null,
  );
}

/// The body for POST /batches/:id/students (a student taken by phone or at the door), or what is wrong.
({Map<String, dynamic>? body, String? error}) studentBody({
  required String student,
  required String age,
  required String parent,
  required String phone,
  required bool firstMonthPaid,
}) {
  final s = student.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.length < 2 || s.length > 60) return (body: null, error: "Enter the student's name");
  final a = age.trim().isEmpty ? null : int.tryParse(age.trim());
  if (age.trim().isNotEmpty && (a == null || a < 2 || a > 99)) return (body: null, error: 'Age: 2 to 99, or leave it out');
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.isNotEmpty && digits.length != 10) return (body: null, error: 'The mobile number has 10 digits');
  return (body: {'student_name': s, 'student_age': a, 'parent_name': parent.trim(), 'phone': digits, 'first_month_paid': firstMonthPaid}, error: null);
}

/// A student's fee in a word: Paid, First fee, Due, Overdue.
String feeWord(Object? state) => switch ('$state') {
  'paid' => 'Paid',
  'first' => 'First fee to come',
  'due' => 'Fee due',
  'overdue' => 'Fee overdue',
  _ => '',
};

/// "12 of 15 seats", or "Full".
String seatsLine(Map b) {
  final seats = (b['seats'] as num?)?.toInt() ?? 0;
  final taken = (b['taken'] as num?)?.toInt() ?? 0;
  if (taken >= seats) return 'Full';
  return '$taken of $seats seats taken';
}

/// The batch's days from its reply, as a set to edit.
Set<int> weekdaysOf(Map b) => {
  for (final d in (b['weekdays'] as List? ?? const []))
    if (d is num) d.toInt(),
};

// ── Gym plans by months, freezing and trials (ClassPlans) ─────────────────

const planMonths = [3, 6, 12];

/// The plans, freeze days and trial part of a batch body, or the first thing wrong.
/// [prices] maps 3, 6 and 12 months to the price typed ('' for not sold).
({Map<String, dynamic>? body, String? error}) batchPlanFields({
  required Map<int, String> prices,
  required String freezeDays,
  required bool trialOn,
  required String trialFee,
}) {
  final plans = <Map<String, int>>[];
  for (final m in planMonths) {
    final t = (prices[m] ?? '').trim();
    if (t.isEmpty) continue;
    final f = _int(t);
    if (f == null || f < 1 || f > 100000 * m) return (body: null, error: 'Give the price for {0} months in rupees'.replaceAll('{0}', '$m'));
    plans.add({'months': m, 'fee': f});
  }
  final d = freezeDays.trim().isEmpty ? 0 : _int(freezeDays);
  if (d == null || d < 0 || d > 90) return (body: null, error: 'Freeze: 0 to 90 days');
  final fee = trialFee.trim().isEmpty ? 0 : _int(trialFee);
  if (trialOn && (fee == null || fee < 0 || fee > 2000)) return (body: null, error: 'The trial costs ₹0 to ₹2000');
  return (body: {'plans': plans, 'freeze_days': d, 'trial': trialOn ? {'fee': fee} : null}, error: null);
}

/// A batch's plans from its reply: months to the price, for the form.
Map<int, String> planPricesOf(Map? b) => {
  for (final p in (b?['plans'] as List? ?? const []))
    if (p is Map && p['months'] is num) (p['months'] as num).toInt(): '${(p['fee'] as num?)?.round() ?? ''}',
};

/// "3 months ₹3,300 · 12 months ₹11,000", in the words given by [t].
String plansLine(Map b, String Function(String) t, String Function(Object?) money) => [
  for (final p in (b['plans'] as List? ?? const []))
    if (p is Map) '${t('{0} months').replaceAll('{0}', '${p['months']}')} ${money(p['fee'])}',
].join(' · ');

/// "Trial ₹100", "Free trial", or ''.
String trialLine(Map b, String Function(String) t, String Function(Object?) money) {
  final trial = b['trial'];
  if (trial is! Map) return '';
  final fee = (trial['fee'] as num?) ?? 0;
  return fee > 0 ? t('Trial {0}').replaceAll('{0}', money(fee)) : t('Free trial');
}

/// The freeze body {from, days}, or what is wrong: [left] days are allowed.
({Map<String, dynamic>? body, String? error}) freezeBody({required String from, required String days, required int left}) {
  final d = _int(days);
  if (d == null || d < 1 || d > left) return (body: null, error: 'Freeze for 1 to {0} days'.replaceAll('{0}', '$left'));
  return (body: {'from': from, 'days': d}, error: null);
}


// ── Courses of a set number of classes (ClassCourse) ─────────────────────

/// The course part of a batch body: {'course': null} for a monthly batch, else
/// {'course': {sessions, note}}, or the first thing wrong.
({Map<String, dynamic>? body, String? error}) courseFields({required bool on, required String sessions, required String note}) {
  if (!on) return (body: {'course': null}, error: null);
  final n = _int(sessions);
  if (n == null || n < 1 || n > 100) return (body: null, error: 'A course has 1 to 100 classes');
  final t = note.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (t.length > 120) return (body: null, error: 'Keep "what it includes" under 120 characters');
  return (body: {'course': {'sessions': n, 'note': t}, 'plans': const [], 'freeze_days': 0}, error: null);
}

/// "15 classes · LLR included", or '' for a monthly batch.
String courseLine(Map b, String Function(String) t) {
  final c = b['course'];
  if (c is! Map) return '';
  final note = '${c['note'] ?? ''}'.trim();
  return [t('{0} classes').replaceAll('{0}', '${c['sessions']}'), if (note.isNotEmpty) note].join(' · ');
}

/// "4 of 15 classes done", "Finished: all 15 classes", or ''.
String courseProgress(Map s, String Function(String) t) {
  final c = s['course'];
  if (c is! Map) return '';
  if (s['state'] == 'finished') return t('Finished: all {0} classes').replaceAll('{0}', '${c['sessions']}');
  return t('{0} of {1} classes done').replaceAll('{0}', '${c['done']}').replaceAll('{1}', '${c['sessions']}');
}
