import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'class_fields.dart';
import 'owner_copy.dart';

String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

TimeOfDay? _time(String? hhmm) {
  final p = (hhmm ?? '').split(':');
  final h = int.tryParse(p.first), m = int.tryParse(p.length > 1 ? p[1] : '');
  return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
}

String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "Mon, Wed, Fri" in the owner's language, from the batch's days.
String _days(Map b) {
  final days = weekdaysOf(b).toList()..sort();
  if (days.length == 7) return ot('Every day');
  return days.map((d) => ot(classDayNames[d]!)).join(', ');
}

String _seats(Map b) {
  final seats = (b['seats'] as num?)?.toInt() ?? 0;
  final taken = (b['taken'] as num?)?.toInt() ?? 0;
  return taken >= seats ? ot('Full') : otf('{0} of {1} seats taken', ['$taken', '$seats']);
}

/// A class business's batches: each with its days, time, seats and fee; tap one for its
/// students; add or change a batch; and the fees due across all batches.
class ClassBatchesScreen extends StatefulWidget {
  final int courtId;
  final bool canEdit;
  const ClassBatchesScreen({super.key, required this.courtId, this.canEdit = true});

  @override
  State<ClassBatchesScreen> createState() => _ClassBatchesScreenState();
}

class _ClassBatchesScreenState extends State<ClassBatchesScreen> {
  List<Map<String, dynamic>>? _batches;
  int _feesDue = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/batches');
      int due = _feesDue;
      try {
        final fees = await Api().get('/places/${widget.courtId}/fees');
        due = rowsOf(fees.data, 'students').length;
      } catch (_) {
        // Staff who can't see fees still see the batches.
      }
      if (!mounted) return;
      setState(() {
        _batches = rowsOf(res.data, 'batches');
        _feesDue = due;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: ot('Could not load the batches.')));
    }
  }

  Future<void> _edit([Map<String, dynamic>? batch]) async {
    final saved = await showAppSheet<bool>(
      context: context,
      builder: (_) => BatchSheet(courtId: widget.courtId, batch: batch),
    );
    if (saved == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final batches = _batches;
    return Scaffold(
      appBar: AppBar(title: Text(ot('Batches'))),
      floatingActionButton: widget.canEdit && batches != null
          ? FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: Text(ot('Add a batch')))
          : null,
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : batches == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  if (_feesDue > 0)
                    Card(
                      color: AppColors.warningLight,
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ListTile(
                        leading: const Icon(Icons.currency_rupee),
                        title: Text(_feesDue == 1 ? ot('1 fee to collect') : otf('{0} fees to collect', ['$_feesDue'])),
                        subtitle: Text(ot('Due or overdue this month')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(context, MaterialPageRoute(builder: (_) => FeesDueScreen(courtId: widget.courtId)));
                          if (mounted) _load();
                        },
                      ),
                    ),
                  if (batches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        ot('No batches yet. Add one with its days, time, seats and monthly fee, and students can join.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  for (final b in batches) _card(b),
                ],
              ),
            ),
    );
  }

  Widget _card(Map<String, dynamic> b) {
    final closed = b['status'] == 'closed';
    final start = '${b['start_time']}', end = '${b['end_time']}';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => BatchStudentsScreen(batch: b, canEdit: widget.canEdit),
            ),
          );
          if (mounted) _load();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text('${b['name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        ),
                        if (closed) ...[
                          const SizedBox(width: 8),
                          Text(
                            ot('Closed'),
                            style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ],
                    ),
                    Text('${_days(b)} · ${clockRange(start, end)}', style: const TextStyle(color: AppColors.textSecondary)),
                    Text(
                      [
                        _seats(b),
                        b['course'] is Map ? otf('{0} for the course', [rupees(b['fee'])]) : otf('{0} a month', [rupees(b['fee'])]),
                        if (b['mode'] == 'online') ot('Online'),
                        if ('${b['for_whom'] ?? ''}'.isNotEmpty) '${b['for_whom']}',
                      ].join(' · '),
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    if (courseLine(b, ot).isNotEmpty || plansLine(b, ot, rupees).isNotEmpty || trialLine(b, ot, rupees).isNotEmpty)
                      Text(
                        [courseLine(b, ot), plansLine(b, ot, rupees), trialLine(b, ot, rupees)].where((x) => x.isNotEmpty).join(' · '),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              if (widget.canEdit) IconButton(tooltip: ot('Change batch'), onPressed: () => _edit(b), icon: const Icon(Icons.edit_outlined)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add a batch or change one: name, who it is for, days, start and end, seats, fee, at the
/// class or online, the start date, and open or closed. Pops true once saved.
class BatchSheet extends StatefulWidget {
  final int courtId;
  final Map<String, dynamic>? batch;
  const BatchSheet({super.key, required this.courtId, this.batch});

  @override
  State<BatchSheet> createState() => _BatchSheetState();
}

class _BatchSheetState extends State<BatchSheet> {
  late final _name = TextEditingController(text: '${widget.batch?['name'] ?? ''}');
  late final _forWhom = TextEditingController(text: '${widget.batch?['for_whom'] ?? ''}');
  late final _seats = TextEditingController(text: '${widget.batch?['seats'] ?? ''}');
  late final _fee = TextEditingController(text: widget.batch == null ? '' : '${(widget.batch!['fee'] as num?)?.round() ?? ''}');
  late final Set<int> _days = widget.batch == null ? <int>{} : weekdaysOf(widget.batch!);
  late String? _start = widget.batch?['start_time'] as String?;
  late String? _end = widget.batch?['end_time'] as String?;
  late String _mode = '${widget.batch?['mode'] ?? 'place'}';
  late String? _startsOn = widget.batch?['starts_on'] as String?;
  late bool _open = widget.batch?['status'] != 'closed';
  bool _busy = false;
  // Gyms: 3, 6 and 12 months for one price, freezing, and a trial day.
  late final Map<int, TextEditingController> _plans = {
    for (final m in planMonths) m: TextEditingController(text: planPricesOf(widget.batch)[m] ?? ''),
  };
  late final _freeze = TextEditingController(text: '${widget.batch?['freeze_days'] ?? 0}');
  late bool _trialOn = widget.batch?['trial'] is Map;
  late final _trialFee = TextEditingController(text: widget.batch?['trial'] is Map ? '${((widget.batch!['trial'] as Map)['fee'] as num?)?.round() ?? 0}' : '');
  // Driving schools, music and dance: a course of a set number of classes for one price.
  late bool _courseOn = widget.batch?['course'] is Map;
  late final _sessions = TextEditingController(text: widget.batch?['course'] is Map ? '${(widget.batch!['course'] as Map)['sessions'] ?? ''}' : '');
  late final _courseNote = TextEditingController(text: widget.batch?['course'] is Map ? '${(widget.batch!['course'] as Map)['note'] ?? ''}' : '');

  @override
  void dispose() {
    for (final c in [_name, _forWhom, _seats, _fee, _freeze, _trialFee, _sessions, _courseNote, ..._plans.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickTime(bool start) async {
    final t = await showTimePicker(
      context: context,
      initialTime: _time(start ? _start : _end) ?? TimeOfDay(hour: start ? 17 : 18, minute: 0),
    );
    if (t == null || !mounted) return;
    setState(() => start ? _start = _hhmm(t) : _end = _hhmm(t));
  }

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_startsOn ?? '') ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: now.add(const Duration(days: 180)),
      helpText: ot('The first class'),
    );
    if (d != null && mounted) setState(() => _startsOn = _ymd(d));
  }

  Future<void> _save() async {
    final r = batchBody(
      name: _name.text,
      forWhom: _forWhom.text,
      weekdays: _days,
      start: _start,
      end: _end,
      seats: _seats.text,
      fee: _fee.text,
      mode: _mode,
      startsOn: _startsOn,
      open: _open,
    );
    if (r.error != null) {
      context.toastError(ot(r.error!));
      return;
    }
    final p = batchPlanFields(prices: {for (final e in _plans.entries) e.key: e.value.text}, freezeDays: _freeze.text, trialOn: _trialOn, trialFee: _trialFee.text);
    if (p.error != null) {
      final months = RegExp(r'\d+ months').hasMatch(p.error!) ? RegExp(r'\d+').firstMatch(p.error!)!.group(0)! : null;
      context.toastError(months != null ? otf('Give the price for {0} months in rupees', [months]) : ot(p.error!));
      return;
    }
    final c = courseFields(on: _courseOn, sessions: _sessions.text, note: _courseNote.text);
    if (c.error != null) {
      context.toastError(ot(c.error!));
      return;
    }
    setState(() => _busy = true);
    try {
      final id = widget.batch?['id'];
      await Api().post(id == null ? '/places/${widget.courtId}/batches' : '/batches/$id', data: {...r.body!, ...p.body!, ...c.body!});
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess(id == null ? ot('Batch added.') : ot('Batch saved.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: ot('Could not save the batch.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.batch != null;
    return FormSheet(
      title: editing ? ot('Change batch') : ot('Add a batch'),
      subtitle: editing ? ot('Students are told if the days, time or fee change.') : ot('Students join a batch and pay its fee each month.'),
      submitLabel: _busy ? ot('Saving…') : ot('Save batch'),
      onSubmit: _busy ? null : _save,
      cancelLabel: ot('Cancel'),
      children: [
        AppTextField(controller: _name, label: ot('Name'), hint: ot('Class 10 Maths, Beginners, Level 1…'), maxLength: 60),
        AppTextField(controller: _forWhom, label: ot('Who it is for (optional)'), hint: ot('Ages 6 to 10, state board…'), maxLength: 60),
        Text(ot('Days'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final e in classDayNames.entries)
              FilterChip(
                label: Text(ot(e.value)),
                selected: _days.contains(e.key),
                onSelected: (on) => setState(() => on ? _days.add(e.key) : _days.remove(e.key)),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => _pickTime(true), child: Text(_start == null ? ot('Starts at') : otf('Starts {0}', [clock(_start)]))),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(onPressed: () => _pickTime(false), child: Text(_end == null ? ot('Ends at') : otf('Ends {0}', [clock(_end)]))),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: AppTextField(controller: _seats, label: ot('Seats'), keyboardType: TextInputType.number),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppTextField(controller: _fee, label: _courseOn ? ot('Course fee (₹)') : ot('Fee a month (₹)'), keyboardType: TextInputType.number),
            ),
          ],
        ),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'place', label: Text(ot('At the class'))),
            ButtonSegment(value: 'online', label: Text(ot('Online'))),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                _startsOn == null ? ot('Already running') : otf('Starts on {0}', [otDay(DateTime.parse(_startsOn!), relative: false)]),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            TextButton(onPressed: _pickStart, child: Text(ot('Start date'))),
            if (_startsOn != null) IconButton(tooltip: ot('Already running'), onPressed: () => setState(() => _startsOn = null), icon: const Icon(Icons.close)),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(ot('A course of set classes')),
          subtitle: Text(ot('Like 15 driving classes for one price, paid once. You mark each class done.')),
          value: _courseOn,
          onChanged: (v) => setState(() => _courseOn = v),
        ),
        if (_courseOn) ...[
          AppTextField(controller: _sessions, label: ot('Number of classes'), keyboardType: TextInputType.number),
          AppTextField(controller: _courseNote, label: ot('What it includes (optional)'), hint: ot('LLR included, study material…'), maxLength: 120),
        ],
        if (!_courseOn) ...[
        Text(ot('Longer plans (optional)'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(ot('For gyms: members pay for 3, 6 or 12 months at once, usually for less.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        Row(
          children: [
            for (final m in planMonths) ...[
              if (m != planMonths.first) const SizedBox(width: 8),
              Expanded(
                child: AppTextField(controller: _plans[m]!, label: otf('{0} months (₹)', ['$m']), keyboardType: TextInputType.number),
              ),
            ],
          ],
        ),
        AppTextField(
          controller: _freeze,
          label: ot('Freeze days allowed'),
          helperText: ot('A paid member can pause for this many days each time they pay. 0 for none.'),
          keyboardType: TextInputType.number,
        ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(ot('Offer a trial day')),
          subtitle: Text(ot('One trial per person, on a class day in the next two weeks.')),
          value: _trialOn,
          onChanged: (v) => setState(() => _trialOn = v),
        ),
        if (_trialOn) AppTextField(controller: _trialFee, label: ot('Trial price (₹)'), helperText: ot('0 for free, up to ₹2000. Paid at the class.'), keyboardType: TextInputType.number),
        if (editing)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(ot('Taking new students')),
            subtitle: Text(ot('Off: the batch is closed to new students. Those in it stay.')),
            value: _open,
            onChanged: (v) => setState(() => _open = v),
          ),
      ],
    );
  }
}

/// One batch's students: each with who to call, the date joined and the fee; mark the fee
/// paid, remove a student with a reason; add a student taken by phone or at the door.
class BatchStudentsScreen extends StatefulWidget {
  final Map<String, dynamic> batch;
  final bool canEdit;
  const BatchStudentsScreen({super.key, required this.batch, this.canEdit = true});

  @override
  State<BatchStudentsScreen> createState() => _BatchStudentsScreenState();
}

class _BatchStudentsScreenState extends State<BatchStudentsScreen> {
  List<Map<String, dynamic>>? _students;
  List<Map<String, dynamic>> _trials = const [];
  String? _error;
  int? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/batches/${widget.batch['id']}/students');
      var trials = _trials;
      try {
        final t = await Api().get('/places/${widget.batch['place_id']}/trials');
        trials = [for (final r in rowsOf(t.data, 'trials')) if (r['batch_id'] == widget.batch['id']) r];
      } catch (_) {
        // Trials are extra: the students still show.
      }
      if (!mounted) return;
      setState(() {
        _students = rowsOf(res.data, 'students');
        _trials = trials;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: ot('Could not load the students.')));
    }
  }

  Widget _trialCard(Map<String, dynamic> t) {
    final who = t['customer'] is Map ? t['customer'] as Map : const {};
    final phone = '${who['phone'] ?? ''}';
    final fee = (t['fee'] as num?) ?? 0;
    return Card(
      margin: const EdgeInsets.only(top: 6),
      child: ListTile(
        title: Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text([otDay(DateTime.parse('${t['date']}')), fee > 0 ? otf('Trial {0}', [rupees(fee)]) : ot('Free trial')].join(' · ')),
        trailing: Wrap(
          children: [
            if (phone.isNotEmpty) IconButton(tooltip: ot('Call'), onPressed: () => launchUrl(Uri.parse('tel:$phone')), icon: const Icon(Icons.call_outlined)),
            if (widget.canEdit && t['can_cancel'] == true)
              IconButton(tooltip: ot('Cancel trial'), onPressed: _busy == -(t['id'] as int) ? null : () => _cancelTrial(t), icon: const Icon(Icons.close)),
          ],
        ),
      ),
    );
  }

  Future<void> _cancelTrial(Map<String, dynamic> t) async {
    setState(() => _busy = -(t['id'] as int));
    try {
      await Api().post('/trials/${t['id']}/cancel', data: const {});
      if (!mounted) return;
      context.toastSuccess(ot('Trial cancelled.'));
      await _load();
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not save.')));
    }
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _add() async {
    final added = await showAppSheet<bool>(
      context: context,
      builder: (_) => AddStudentSheet(batch: widget.batch),
    );
    if (added == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.batch;
    final students = _students;
    final full = students != null && students.length >= ((b['seats'] as num?)?.toInt() ?? 0);
    return Scaffold(
      appBar: AppBar(title: Text('${b['name']}')),
      floatingActionButton: widget.canEdit && students != null && !full && b['status'] != 'closed'
          ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt_1), label: Text(ot('Add a student')))
          : null,
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : students == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  Text(
                    '${_days(b)} · ${clockRange('${b['start_time']}', '${b['end_time']}')} · ${otf('{0} a month', [rupees(b['fee'])])}',
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                  Text(
                    students.length == 1 ? ot('1 student') : otf('{0} students', ['${students.length}']),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (_trials.isNotEmpty) ...[
                    Text(ot('Trials coming'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    for (final t in _trials) _trialCard(t),
                    const SizedBox(height: 8),
                  ],
                  if (students.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        ot('No students yet.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  for (final s in students)
                    StudentCard(
                      student: s,
                      canEdit: widget.canEdit,
                      busy: _busy == s['id'],
                      onBusy: (on) => setState(() => _busy = on ? s['id'] as int : null),
                      onChanged: _load,
                    ),
                ],
              ),
            ),
    );
  }
}

/// A student with who to call and the fee; Paid and Remove for the team.
class StudentCard extends StatelessWidget {
  final Map<String, dynamic> student;
  final bool canEdit;
  final bool busy;
  final bool showBatch;
  final void Function(bool) onBusy;
  final Future<void> Function() onChanged;
  const StudentCard({
    super.key,
    required this.student,
    required this.canEdit,
    required this.busy,
    required this.onBusy,
    required this.onChanged,
    this.showBatch = false,
  });

  Future<void> _paid(BuildContext context) async {
    onBusy(true);
    try {
      await Api().post('/students/${student['id']}/paid', data: const {});
      if (!context.mounted) return;
      HapticFeedback.selectionClick();
      context.toastSuccess(ot('Marked paid.'));
      await onChanged();
    } catch (e) {
      if (context.mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not save.')));
    }
    onBusy(false);
  }

  /// A course class is done ([undo]: take the last one back).
  Future<void> _classDone(BuildContext context, bool undo) async {
    onBusy(true);
    try {
      await Api().post('/students/${student['id']}/class-done', data: {'undo': undo});
      if (!context.mounted) return;
      HapticFeedback.selectionClick();
      context.toastSuccess(undo ? ot('Taken back.') : ot('Class marked done.'));
      await onChanged();
    } catch (e) {
      if (context.mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not save.')));
    }
    onBusy(false);
  }

  /// A member asks at the desk to pause: from today or tomorrow, for some days.
  Future<void> _freeze(BuildContext context) async {
    final left = ((student['freeze'] as Map?)?['left'] as num?)?.toInt() ?? 0;
    final days = TextEditingController(text: '${left < 7 ? left : 7}');
    var tomorrow = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setLocal) => AlertDialog(
          title: Text(otf('Freeze {0}?', ['${student['student']}'])),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(otf('Up to {0} days. The paid-until day moves on by the days frozen.', ['$left'])),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(label: Text(ot('From today')), selected: !tomorrow, onSelected: (_) => setLocal(() => tomorrow = false)),
                  ChoiceChip(label: Text(ot('From tomorrow')), selected: tomorrow, onSelected: (_) => setLocal(() => tomorrow = true)),
                ],
              ),
              const SizedBox(height: 8),
              AppTextField(controller: days, label: ot('Days'), keyboardType: TextInputType.number),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ot('Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(ot('Freeze'))),
          ],
        ),
      ),
    );
    final typed = days.text;
    days.dispose();
    if (ok != true || !context.mounted) return;
    final now = DateTime.now();
    final r = freezeBody(from: _ymd(tomorrow ? now.add(const Duration(days: 1)) : now), days: typed, left: left);
    if (r.error != null) {
      context.toastError(otf('Freeze for 1 to {0} days', ['$left']));
      return;
    }
    onBusy(true);
    try {
      await Api().post('/students/${student['id']}/freeze', data: r.body);
      if (!context.mounted) return;
      context.toastSuccess(ot('Frozen.'));
      await onChanged();
    } catch (e) {
      if (context.mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not save.')));
    }
    onBusy(false);
  }

  Future<void> _remove(BuildContext context) async {
    final reason = TextEditingController();
    final fromApp = student['source'] == 'app';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(otf('Remove {0}?', ['${student['student']}'])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(fromApp ? ot('The parent is told, with your reason. The seat is freed.') : ot('The seat is freed for someone else.')),
            if (fromApp) ...[
              const SizedBox(height: 12),
              AppTextField(controller: reason, label: ot('Reason (optional)'), hint: ot('Fees not paid, moved to another batch…'), maxLength: 200),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ot('Keep'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(ot('Remove'))),
        ],
      ),
    );
    final why = reason.text;
    reason.dispose();
    if (ok != true || !context.mounted) return;
    onBusy(true);
    try {
      await Api().post('/students/${student['id']}/leave', data: {'reason': why});
      if (!context.mounted) return;
      context.toastSuccess(ot('Student removed.'));
      await onChanged();
    } catch (e) {
      if (context.mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not remove the student.')));
    }
    onBusy(false);
  }

  @override
  Widget build(BuildContext context) {
    final s = student;
    final parent = s['parent'] is Map ? s['parent'] as Map : const {};
    final phone = '${parent['phone'] ?? ''}';
    final state = '${s['fee_state']}';
    final due = DateTime.tryParse('${s['due_on'] ?? ''}');
    final late = state == 'due' || state == 'overdue';
    final months = (s['plan_months'] as num?)?.toInt() ?? 1;
    final f = s['freeze'];
    final frozen = f is Map && f['until'] != null ? f : null;
    final feeLine = switch (state) {
      'paid' => due == null ? ot('Paid') : otf('Paid until {0}', [otDay(due, relative: false)]),
      'first' => due == null ? ot(feeWord(state)) : otf('First fee on {0}', [otDay(due, relative: false)]),
      _ => due == null ? ot(feeWord(state)) : otf('{0} since {1}', [ot(feeWord(state)), otDay(due, relative: false)]),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                s['student'],
                if (s['age'] != null) otf('{0} years', ['${s['age']}']),
              ].join(' · '),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            // On its own line: in Tamil the fee line is long.
            Text(
              feeLine,
              style: TextStyle(color: state == 'overdue' ? AppColors.error : (late ? AppColors.accentDark : AppColors.secondary), fontWeight: FontWeight.w700),
            ),
            if (showBatch) Text('${s['batch']}', style: const TextStyle(color: AppColors.textSecondary)),
            if (courseProgress(s, ot).isNotEmpty) Text(courseProgress(s, ot), style: const TextStyle(fontWeight: FontWeight.w700)),
            if (frozen != null)
              Text(
                otf('Frozen {0} to {1}', [otDay(DateTime.parse('${frozen['from']}'), relative: false), otDay(DateTime.parse('${frozen['until']}'), relative: false)]),
                style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700),
              ),
            Text(
              [
                otf('Parent: {0}', ['${parent['name'] ?? '-'}']),
                if (s['source'] == 'business') ot('By phone'),
                s['course'] is Map
                    ? otf('{0} for the course', [rupees(s['fee'])])
                    : months > 1
                    ? otf('{0}-month plan {1}', ['$months', rupees(s['plan_fee'])])
                    : otf('{0} a month', [rupees(s['fee'])]),
              ].join(' · '),
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            Wrap(
              spacing: 4,
              children: [
                if (phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: Text(ot('Call')),
                  ),
                if (canEdit && s['course'] is Map && s['state'] == 'active')
                  TextButton(onPressed: busy ? null : () => _classDone(context, false), child: Text(ot('Class done'))),
                if (canEdit && s['course'] is Map && ((s['course'] as Map)['done'] as num? ?? 0) > 0)
                  TextButton(onPressed: busy ? null : () => _classDone(context, true), child: Text(ot('Undo last class'))),
                if (canEdit && (s['fee'] as num? ?? 0) > 0 && !(s['course'] is Map && state == 'paid'))
                  TextButton(
                    onPressed: busy ? null : () => _paid(context),
                    child: Text(late || state == 'first' ? ot('Mark fee paid') : ot('Paid next month')),
                  ),
                if (canEdit && s['can_freeze'] == true)
                  TextButton(onPressed: busy ? null : () => _freeze(context), child: Text(ot('Freeze'))),
                if (canEdit)
                  TextButton(
                    onPressed: busy ? null : () => _remove(context),
                    child: Text(ot('Remove'), style: const TextStyle(color: AppColors.error)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A student taken by phone or at the door: their name and age, who to call, and whether
/// the first month is paid. Pops true once added.
class AddStudentSheet extends StatefulWidget {
  final Map<String, dynamic> batch;
  const AddStudentSheet({super.key, required this.batch});

  @override
  State<AddStudentSheet> createState() => _AddStudentSheetState();
}

class _AddStudentSheetState extends State<AddStudentSheet> {
  final _student = TextEditingController();
  final _age = TextEditingController();
  final _parent = TextEditingController();
  final _phone = TextEditingController();
  bool _paid = false;
  bool _busy = false;
  int _plan = 1;

  @override
  void dispose() {
    for (final c in [_student, _age, _parent, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final r = studentBody(student: _student.text, age: _age.text, parent: _parent.text, phone: _phone.text, firstMonthPaid: _paid);
    if (r.error != null) {
      context.toastError(ot(r.error!));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api().post('/batches/${widget.batch['id']}/students', data: {...r.body!, 'plan_months': _plan});
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess(ot('Student added.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: ot('Could not add the student.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plans = [for (final p in (widget.batch['plans'] as List? ?? const [])) if (p is Map) p];
    final chosen = plans.where((p) => p['months'] == _plan).firstOrNull;
    final fee = chosen != null ? chosen['fee'] as num : widget.batch['fee'] as num? ?? 0;
    return FormSheet(
      title: ot('Add a student'),
      subtitle: '${widget.batch['name']} · ${ot('By phone or at the door')}',
      submitLabel: _busy ? ot('Saving…') : ot('Add student'),
      onSubmit: _busy ? null : _save,
      cancelLabel: ot('Cancel'),
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: AppTextField(controller: _student, label: ot("Student's name"), maxLength: 60),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppTextField(controller: _age, label: ot('Age'), keyboardType: TextInputType.number),
            ),
          ],
        ),
        AppTextField(controller: _parent, label: ot('Parent or name to call (optional)'), maxLength: 60),
        PhoneField(controller: _phone, label: ot('Mobile number (optional)')),
        if (plans.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(label: Text(otf('{0} a month', [rupees(widget.batch['fee'])])), selected: _plan == 1, onSelected: (_) => setState(() => _plan = 1)),
              for (final p in plans)
                ChoiceChip(
                  label: Text('${otf('{0} months', ['${p['months']}'])} ${rupees(p['fee'])}'),
                  selected: _plan == p['months'],
                  onSelected: (_) => setState(() => _plan = (p['months'] as num).toInt()),
                ),
            ],
          ),
        if (fee > 0)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _paid,
            onChanged: (v) => setState(() => _paid = v ?? false),
            title: Text(
              widget.batch['course'] is Map
                  ? otf('Course fee paid ({0})', [rupees(fee)])
                  : _plan > 1
                  ? otf('Plan paid ({0})', [rupees(fee)])
                  : otf('First month paid ({0})', [rupees(fee)]),
            ),
          ),
      ],
    );
  }
}

/// The fees due and overdue across all batches, the longest waiting first.
class FeesDueScreen extends StatefulWidget {
  final int courtId;
  const FeesDueScreen({super.key, required this.courtId});

  @override
  State<FeesDueScreen> createState() => _FeesDueScreenState();
}

class _FeesDueScreenState extends State<FeesDueScreen> {
  List<Map<String, dynamic>>? _students;
  String? _error;
  int? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/fees');
      if (!mounted) return;
      setState(() {
        _students = rowsOf(res.data, 'students');
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: ot('Could not load the fees.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final students = _students;
    final total = (students ?? const []).fold<num>(0, (s, r) => s + ((r['fee'] as num?) ?? 0));
    return Scaffold(
      appBar: AppBar(title: Text(ot('Fees to collect'))),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : students == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (students.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        ot('Every fee is paid.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        otf('{0} from {1}', [
                          rupees(total),
                          students.length == 1 ? ot('1 student') : otf('{0} students', ['${students.length}']),
                        ]),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  for (final s in students)
                    StudentCard(
                      student: s,
                      canEdit: true,
                      showBatch: true,
                      busy: _busy == s['id'],
                      onBusy: (on) => setState(() => _busy = on ? s['id'] as int : null),
                      onChanged: _load,
                    ),
                ],
              ),
            ),
    );
  }
}
