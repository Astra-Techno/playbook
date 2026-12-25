/// Request bodies and display lines for venue onboarding. No widgets, so tests can run them.
///
/// The server is the authority on every check; these only shape what the screens send and show.
library;

int? asInt(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse('${raw ?? ''}');
}

double? asDouble(dynamic raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse('${raw ?? ''}'.replaceAll(',', '').replaceAll('₹', '').trim());
}

Map<String, dynamic> asMap(dynamic raw) => raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};

List<Map<String, dynamic>> asMapList(dynamic raw) =>
    raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

/// One case as the screens use it.
class SetupCase {
  final int id;
  final int revision;
  final String stage;
  final String source;
  final String ownerPhone;
  final String? role;
  final bool accepted;
  final bool cancelled;
  final int? courtId;
  final Map<String, dynamic> draft;
  final Map<String, dynamic> summary;
  final String venueName;

  const SetupCase({
    required this.id,
    required this.revision,
    required this.stage,
    required this.source,
    required this.ownerPhone,
    required this.role,
    required this.accepted,
    required this.cancelled,
    required this.courtId,
    required this.draft,
    required this.summary,
    required this.venueName,
  });

  factory SetupCase.fromJson(dynamic raw) {
    final m = asMap(raw);
    final draft = asMap(m['draft']);
    return SetupCase(
      id: asInt(m['id']) ?? 0,
      revision: asInt(m['revision']) ?? 0,
      stage: '${m['stage'] ?? 'draft'}',
      source: '${m['source'] ?? 'assisted'}',
      ownerPhone: '${m['owner_phone'] ?? ''}',
      role: m['your_role'] as String?,
      accepted: m['accepted'] == true,
      cancelled: m['cancelled'] == true,
      courtId: asInt(m['court_id']),
      draft: draft,
      summary: asMap(m['summary']),
      venueName: '${m['venue_name'] ?? asMap(draft['venue'])['name'] ?? ''}',
    );
  }

  Map<String, dynamic> get venue => asMap(draft['venue']);
  Map<String, dynamic> get schedule => asMap(draft['schedule']);
  List<Map<String, dynamic>> get plans => asMapList(draft['plans']);
  bool get canConfirm => summary['can_confirm'] == true;
  List<String> get missing => (summary['missing'] is List) ? List<String>.from((summary['missing'] as List).map((e) => '$e')) : const [];
  bool get isExecutive => role == 'executive' || role == 'admin';

  /// The owner of an assisted setup only checks the summary; a self-service owner fills it in.
  bool get canEdit => !accepted && !cancelled && (isExecutive || source == 'self');
}

/// The six questions as typed on the screen. Empty strings mean "not answered yet".
class SixAnswers {
  String sport;
  String courts;
  String open;
  String close;
  String priceNormal;
  String pricePeak;
  String collection;

  SixAnswers({
    this.sport = '',
    this.courts = '',
    this.open = '06:00',
    this.close = '22:00',
    this.priceNormal = '',
    this.pricePeak = '',
    this.collection = 'desk',
  });

  factory SixAnswers.fromSchedule(Map<String, dynamic> s) => SixAnswers(
        sport: '${s['sport'] ?? ''}',
        courts: s['courts'] == null ? '' : '${s['courts']}',
        open: '${s['open'] ?? '06:00'}',
        close: '${s['close'] ?? '22:00'}',
        priceNormal: s['price_normal'] == null ? '' : rupeeText(s['price_normal']),
        pricePeak: s['price_peak'] == null ? '' : rupeeText(s['price_peak']),
        collection: s['collection'] == 'desk_and_online' ? 'desk_and_online' : 'desk',
      );

  /// What the screen still needs before saving, as plain reasons. Empty when ready.
  List<String> problems() {
    final out = <String>[];
    if (sport.isEmpty) out.add('Pick the sport.');
    final n = int.tryParse(courts.trim());
    if (n == null || n < 1 || n > 20) out.add('How many courts? Enter 1 to 20.');
    if (minutesOf(close) <= minutesOf(open)) out.add('Closing time must be after opening time.');
    final p = asDouble(priceNormal);
    if (p == null || p <= 0) out.add('Enter the normal price per hour.');
    if (pricePeak.trim().isNotEmpty) {
      final q = asDouble(pricePeak);
      if (q == null || q <= 0) out.add('Enter the evening and weekend price, or leave it blank.');
    }
    return out;
  }

  Map<String, dynamic> toStep() => {
        'sport': sport,
        'courts': int.tryParse(courts.trim()) ?? 0,
        'open': open,
        'close': close,
        'price_normal': asDouble(priceNormal),
        if (pricePeak.trim().isNotEmpty) 'price_peak': asDouble(pricePeak),
        'collection': collection,
      };
}

/// Minutes after midnight for "HH:MM"; "24:00" is midnight at the end of the day.
int minutesOf(String hhmm) {
  final parts = hhmm.split(':');
  final h = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
  final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
  return h * 60 + m;
}

/// Hours offered for opening and closing. Closing adds midnight.
List<String> setupHours({bool closing = false}) => [
      for (var h = 0; h < 24; h++) '${h.toString().padLeft(2, '0')}:00',
      if (closing) '24:00',
    ];

/// "6 AM", "10 PM", "Midnight".
String clockLabel(String hhmm) {
  final mins = minutesOf(hhmm);
  if (mins == 0 || mins == 1440) return 'Midnight';
  if (mins == 720) return 'Noon';
  final h = mins ~/ 60;
  final m = mins % 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  final suffix = h < 12 ? 'AM' : 'PM';
  return m == 0 ? '$h12 $suffix' : '$h12:${m.toString().padLeft(2, '0')} $suffix';
}

/// 500 → "500", 499.5 → "499.50".
String rupeeText(dynamic raw) {
  final v = asDouble(raw) ?? 0;
  return v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
}

/// ₹ with Indian grouping: 123456 → "₹1,23,456".
String inr(dynamic raw) {
  final v = asDouble(raw) ?? 0;
  final whole = v.abs().floor();
  final paise = ((v.abs() - whole) * 100).round();
  var digits = '$whole';
  if (digits.length > 3) {
    final last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    digits = '${groups.join(',')},$last3';
  }
  final sign = v < 0 ? '-' : '';
  return paise == 0 ? '$sign₹$digits' : '$sign₹$digits.${paise.toString().padLeft(2, '0')}';
}

/// Sports the setup offers, with the label shown. Keys match the server list.
const setupSports = <String, String>{
  'badminton': 'Badminton',
  'turf': 'Turf',
  'football': 'Football',
  'cricket': 'Cricket',
  'tennis': 'Tennis',
  'pickleball': 'Pickleball',
  'basketball': 'Basketball',
  'volleyball': 'Volleyball',
  'table_tennis': 'Table tennis',
  'squash': 'Squash',
  'swimming': 'Swimming',
  'gym': 'Gym',
  'other': 'Other',
};

/// One plan row on the plans step.
class PlanDraft {
  String clientId;
  String name;
  String days;
  String price;

  PlanDraft({required this.clientId, this.name = '', this.days = '30', this.price = ''});

  factory PlanDraft.fromJson(Map<String, dynamic> m) => PlanDraft(
        clientId: '${m['client_id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        days: '${m['duration_days'] ?? 30}',
        price: m['price'] == null ? '' : rupeeText(m['price']),
      );

  bool get isBlank => name.trim().isEmpty && price.trim().isEmpty;

  Map<String, dynamic> toJson() => {
        'client_id': clientId,
        'name': name.trim(),
        'duration_days': int.tryParse(days.trim()) ?? 0,
        'price': asDouble(price) ?? -1,
      };
}

/// A fresh client id for a new plan that does not clash with [existing].
String nextPlanId(Iterable<PlanDraft> existing) {
  var n = existing.length + 1;
  final taken = existing.map((p) => p.clientId).toSet();
  while (taken.contains('plan-$n')) {
    n++;
  }
  return 'plan-$n';
}

/// Plans with something typed in, ready to save. Blank rows are dropped.
List<Map<String, dynamic>> plansStep(List<PlanDraft> plans) => [
      for (final p in plans)
        if (!p.isBlank) p.toJson(),
    ];

/// Body for PUT /onboarding/cases/{id}.
Map<String, dynamic> saveStepBody({required int revision, required String step, required dynamic value}) =>
    {'revision': revision, 'step': step, 'value': value};

/// The lines the summary card shows, in order. Each is (label, value).
List<(String, String)> summaryLines(Map<String, dynamic> summary) {
  final out = <(String, String)>[];
  final courts = (summary['courts'] is List) ? (summary['courts'] as List).length : 0;
  final sport = setupSports['${summary['sport'] ?? ''}'] ?? '';
  if (courts > 0) out.add(('Courts', '$courts${sport.isEmpty ? '' : ' · $sport'}'));
  final hours = asMap(summary['hours']);
  if (hours.isNotEmpty) out.add(('Hours', '${clockLabel('${hours['open']}')} to ${clockLabel('${hours['close']}')}'));
  final prices = asMap(summary['prices']);
  if (prices.isNotEmpty) {
    out.add(('Normal price', '${inr(prices['normal'])} an hour'));
    if (asDouble(prices['evening_weekend']) != asDouble(prices['normal'])) {
      out.add((
        'Evening and weekend',
        '${inr(prices['evening_weekend'])} an hour · weekdays ${clockLabel('${prices['evening_start']}')} to ${clockLabel('${prices['evening_end']}')}, all weekend',
      ));
    }
  }
  final plans = asMapList(summary['plans']);
  if (plans.isNotEmpty) {
    out.add(('Plans', plans.map((p) => '${p['name']} · ${p['duration_days']} days · ${inr(p['price'])}').join('\n')));
  }
  final members = asMap(summary['members']);
  if (members.isNotEmpty) {
    final ready = asInt(members['ready']) ?? 0;
    final owed = asDouble(members['total_owed']) ?? 0;
    final owing = asInt(members['owing']) ?? 0;
    out.add(('Members', owing > 0 ? '$ready · $owing owe ${inr(owed)} in total' : '$ready'));
  }
  final defaults = asMap(summary['defaults']);
  for (final key in ['payment', 'cancellation', 'visibility', 'reminders']) {
    final v = defaults[key];
    if (v is String && v.isNotEmpty) out.add((_defaultLabel(key), v));
  }
  return out;
}

String _defaultLabel(String key) => switch (key) {
      'payment' => 'Payment',
      'cancellation' => 'Cancellation',
      'visibility' => 'Players',
      'reminders' => 'Messages',
      _ => key,
    };

/// Why the summary cannot be confirmed yet, as plain sentences.
List<String> missingLines(List<String> codes) => [
      for (final c in codes)
        switch (c) {
          'NAME' => 'The venue needs a name.',
          'SCHEDULE' => 'Answer the six questions: courts, hours and prices.',
          'MEMBERS_NEED_FIX' => 'Some member rows need a fix or need to be set aside.',
          'MEMBER_PLANS_UNMAPPED' => 'Match every plan word from the ledger to a plan.',
          _ => c,
        },
    ];

/// "******3210" stays as sent; a full number is shown in groups for reading aloud.
String spokenPhone(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.length != 10 || phone.contains('*')) return phone;
  return '${digits.substring(0, 5)} ${digits.substring(5)}';
}

// ── Member import (ledger rows) ─────────────────────────────────────────────

/// One ledger row as typed in the grid. Strings as typed; the server checks them.
class LedgerRow {
  String name;
  String phone;
  String plan;
  String paidOn;
  String endsOn;
  String stillOwes;
  String price;
  bool setAside;
  bool keepBoth;

  LedgerRow({
    this.name = '',
    this.phone = '',
    this.plan = '',
    this.paidOn = '',
    this.endsOn = '',
    this.stillOwes = '',
    this.price = '',
    this.setAside = false,
    this.keepBoth = false,
  });

  factory LedgerRow.fromJson(Map<String, dynamic> m) => LedgerRow(
        name: '${m['name'] ?? ''}',
        phone: '${m['phone'] ?? ''}',
        plan: '${m['plan'] ?? ''}',
        paidOn: '${m['paid_on'] ?? ''}',
        endsOn: '${m['ends_on'] ?? ''}',
        stillOwes: '${m['still_owes'] ?? ''}',
        price: '${m['price'] ?? ''}',
        setAside: m['set_aside'] == true,
        keepBoth: m['keep_both'] == true,
      );

  bool get isBlank => [name, phone, plan, paidOn, endsOn, stillOwes].every((s) => s.trim().isEmpty);

  Map<String, dynamic> toJson() => {
        'name': name.trim(),
        'phone': phone.trim(),
        'plan': plan.trim(),
        'paid_on': paidOn.trim(),
        'ends_on': endsOn.trim(),
        'still_owes': stillOwes.trim(),
        'price': price.trim(),
        'set_aside': setAside,
        'keep_both': keepBoth,
      };
}

/// The grid as the server stores it: blank rows dropped.
List<Map<String, dynamic>> ledgerRowsBody(List<LedgerRow> rows) => [
      for (final r in rows)
        if (!r.isBlank) r.toJson(),
    ];

/// The checked result of one row, from GET or PUT /onboarding/cases/{id}/members.
class CheckedRow {
  final int rowNo;
  final LedgerRow row;
  final String result; // ready | needs_fix | set_aside
  final String status; // active | expired
  final List<Map<String, dynamic>> reasons;

  const CheckedRow({required this.rowNo, required this.row, required this.result, required this.status, required this.reasons});

  factory CheckedRow.fromJson(Map<String, dynamic> m) => CheckedRow(
        rowNo: asInt(m['row_no']) ?? 0,
        row: LedgerRow.fromJson(asMap(m['data'])),
        result: '${m['result'] ?? 'needs_fix'}',
        status: '${m['status'] ?? 'active'}',
        reasons: asMapList(m['reasons']),
      );

  bool get ready => result == 'ready';
  bool get needsFix => result == 'needs_fix';

  /// The reason in the owner's language ('ta' or 'en').
  String reason(String language) {
    if (reasons.isEmpty) return '';
    final first = reasons.first;
    return '${(language == 'ta' ? first['ta'] : null) ?? first['en'] ?? ''}';
  }

  bool get duplicateName => reasons.any((r) => r['code'] == 'DUPLICATE_NAME');
}

/// The review screen's big line: "35 members, 32 ready, 3 need a fix".
String importHeadline(Map<String, dynamic> counts) {
  final total = asInt(counts['total']) ?? 0;
  final ready = asInt(counts['ready']) ?? 0;
  final fix = asInt(counts['needs_fix']) ?? 0;
  final aside = asInt(counts['set_aside']) ?? 0;
  final parts = ['$total members', '$ready ready'];
  if (fix > 0) parts.add(fix == 1 ? '1 needs a fix' : '$fix need a fix');
  if (aside > 0) parts.add('$aside set aside');
  return parts.join(', ');
}

/// The second line: members ending this week and money owed.
String importSubline(Map<String, dynamic> counts) {
  final week = asInt(counts['ending_this_week']) ?? 0;
  final owing = asInt(counts['owing']) ?? 0;
  final parts = <String>[];
  if (week > 0) parts.add('$week end this week');
  if (owing > 0) parts.add('$owing owe ${inr(counts['total_owed'])} in total');
  return parts.join(' · ');
}

/// Plan words from the ledger, grouped by the server, each to be matched to a plan once.
class PlanWord {
  final String key;
  final List<String> words;
  final int members;
  String? planClientId;

  PlanWord({required this.key, required this.words, required this.members, this.planClientId});

  factory PlanWord.fromJson(Map<String, dynamic> m) => PlanWord(
        key: '${m['key'] ?? ''}',
        words: (m['words'] is List) ? List<String>.from((m['words'] as List).map((e) => '$e')) : const [],
        members: asInt(m['members']) ?? 0,
        planClientId: m['plan_client_id'] as String?,
      );

  /// "Morning / mrng (19 members)".
  String get label => '${words.join(' / ')} ($members ${members == 1 ? 'member' : 'members'})';
}

/// Body for PUT /onboarding/cases/{id}/member-plans: one entry per word spelling.
Map<String, dynamic> planMapBody(List<PlanWord> words) => {
      'map': {
        for (final w in words)
          if (w.planClientId != null && w.words.isNotEmpty) w.words.first: w.planClientId,
      },
    };

// ── Going public (owner status card) ────────────────────────────────────────

/// GET /courts/{id}/setup as the status card reads it.
class GoLiveStatus {
  final String state;
  final bool isPublic;
  final bool bookable;
  final bool suspended;
  final bool canSubmit;
  final bool canPublish;
  final bool changedSinceApproval;
  final String? reviewNote;
  final int? firstWeekDay;
  final List<Map<String, dynamic>> checks;

  const GoLiveStatus({
    required this.state,
    required this.isPublic,
    required this.bookable,
    required this.suspended,
    required this.canSubmit,
    required this.canPublish,
    required this.changedSinceApproval,
    required this.reviewNote,
    required this.firstWeekDay,
    required this.checks,
  });

  factory GoLiveStatus.fromJson(dynamic raw) {
    final m = asMap(raw);
    final note = m['review_note'];
    return GoLiveStatus(
      state: '${m['state'] ?? 'live'}',
      isPublic: m['is_public'] == true,
      bookable: m['bookable'] == true,
      suspended: m['suspended'] == true,
      canSubmit: m['can_submit'] == true,
      canPublish: m['can_publish'] == true,
      changedSinceApproval: m['changed_since_approval'] == true,
      reviewNote: note is String && note.trim().isNotEmpty ? note : null,
      firstWeekDay: asInt(m['first_week_day']),
      checks: asMapList(m['checks']),
    );
  }

  List<String> get missing => [for (final c in checks) if (c['ok'] != true) '${c['message'] ?? ''}'];

  /// The card's headline.
  String get headline {
    if (suspended) return 'Suspended by KoCourt';
    switch (state) {
      case 'live':
        return bookable ? 'Customers can find and book this venue' : 'Not taking new bookings';
      case 'approved':
        return 'Checked by KoCourt. Ready when you are';
      case 'pending_review':
        return 'Private · KoCourt is checking it';
      case 'changes_requested':
        return 'Private · KoCourt asked for a change';
      default:
        return 'Private · walk-ins and members only';
    }
  }

  /// One line under the headline.
  String get detail {
    if (suspended) return 'Customers cannot see it or book. Contact KoCourt.';
    switch (state) {
      case 'live':
        return bookable ? 'Use the switch below to pause new bookings.' : 'Turn bookings back on with the switch below.';
      case 'approved':
        return 'Start when the app matches your ledger for a week.';
      case 'pending_review':
        return 'Keep running the desk as usual. The Start button appears after the check.';
      case 'changes_requested':
        return 'Fix the point below, then send it again.';
      default:
        return 'Customers cannot find it yet. Walk-ins, members and the court register all work.';
    }
  }
}
