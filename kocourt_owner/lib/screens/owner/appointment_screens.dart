import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'appointment_fields.dart';
import 'owner_copy.dart';
import 'visit_fields.dart';

/// The menu of a salon, garage or similar, or of a home service: each service or job with
/// its time and price. Customers pick from the shown ones. With none yet, common ones for
/// the kind are one tap away.
class AppointmentMenuScreen extends StatefulWidget {
  final int courtId;
  final String? kind;
  const AppointmentMenuScreen({super.key, required this.courtId, this.kind});

  @override
  State<AppointmentMenuScreen> createState() => _AppointmentMenuScreenState();
}

class _AppointmentMenuScreenState extends State<AppointmentMenuScreen> {
  List<Map<String, dynamic>>? _menu;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/menu');
      if (!mounted) return;
      setState(() {
        _menu = _rows(res.data);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: ot('Could not load the menu.')));
    }
  }

  static List<Map<String, dynamic>> _rows(Object? reply) {
    final list = reply is Map ? reply['menu'] : null;
    return [
      for (final m in (list is List ? list : const []))
        if (m is Map) Map<String, dynamic>.from(m),
    ];
  }

  bool get _visit => isVisitBusiness(widget.kind);

  Future<void> _edit(Map<String, dynamic>? item, {(String, int, int)? suggestion}) async {
    final changed = await showAppSheet<List<Map<String, dynamic>>>(
      context: context,
      builder: (_) => _ServiceSheet(courtId: widget.courtId, item: item, suggestion: suggestion, visit: _visit),
    );
    if (changed != null && mounted) setState(() => _menu = changed);
  }

  @override
  Widget build(BuildContext context) {
    final menu = _menu;
    final taken = {for (final m in menu ?? const <Map<String, dynamic>>[]) '${m['name']}'.toLowerCase()};
    final suggestions = [
      for (final s in [...menuSuggestions(widget.kind), ...visitMenuSuggestions(widget.kind)])
        if (!taken.contains(s.$1.toLowerCase())) s,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(_visit ? ot('Menu of jobs') : ot('Menu of services'))),
      floatingActionButton: menu == null
          ? null
          : FloatingActionButton.extended(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: Text(_visit ? ot('Add a job') : ot('Add a service'))),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : menu == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  Text(
                    _visit
                        ? ot('Customers pick one or more of these, then a day and an arrival window. They pay you after the work; agree any extra parts with them first.')
                        : ot('Customers pick one or more of these, then a time. They pay you at the shop.'),
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  for (final m in menu)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          '${m['name']}',
                          style: TextStyle(fontWeight: FontWeight.w700, color: m['active'] == true ? null : AppColors.textMuted),
                        ),
                        subtitle: Text([durationWord(m['minutes']), rupees(m['price']), if (m['active'] != true) ot('Hidden')].join(' · ')),
                        trailing: const Icon(Icons.edit_outlined, size: 20),
                        onTap: () => _edit(m),
                      ),
                    ),
                  if (suggestions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      menu.isEmpty ? ot('Start with these, and change the times and prices to yours') : ot('Add more'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in suggestions)
                          ActionChip(
                            avatar: const Icon(Icons.add, size: 18),
                            label: Text('${ot(s.$1)} · ${durationWord(s.$2)} · ${rupees(s.$3)}'),
                            onPressed: () => _edit(null, suggestion: s),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// Add or change one service: name, minutes, price, shown or hidden; or remove it.
class _ServiceSheet extends StatefulWidget {
  final int courtId;
  final Map<String, dynamic>? item;
  final (String, int, int)? suggestion;
  final bool visit;
  const _ServiceSheet({required this.courtId, this.item, this.suggestion, this.visit = false});

  @override
  State<_ServiceSheet> createState() => _ServiceSheetState();
}

class _ServiceSheetState extends State<_ServiceSheet> {
  late final _name = TextEditingController(text: widget.item?['name'] ?? (widget.suggestion != null ? ot(widget.suggestion!.$1) : ''));
  late final _minutes = TextEditingController(text: '${widget.item?['minutes'] ?? widget.suggestion?.$2 ?? 30}');
  late final _price = TextEditingController(text: _plain(widget.item?['price'] ?? widget.suggestion?.$3));
  late bool _active = widget.item?['active'] != false;
  // How to get ready ("12 hours fasting"), and the latest start customers can book (null: any time).
  late final _prep = TextEditingController(text: '${widget.item?['prep'] ?? ''}');
  late String? _latest = widget.item?['latest_start'] as String?;
  bool _busy = false;

  static String _plain(Object? v) => v == null ? '' : (v is num && v % 1 == 0 ? '${v.toInt()}' : '$v');

  @override
  void dispose() {
    for (final c in [_name, _minutes, _price, _prep]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final r = menuItemBody(
      name: _name.text,
      minutes: _minutes.text,
      price: _price.text,
      active: _active,
      prep: widget.visit ? null : _prep.text,
      latestStart: _latest,
    );
    if (r.error != null) {
      context.toastError(ot(r.error!));
      return;
    }
    setState(() => _busy = true);
    try {
      final id = widget.item?['id'];
      final res = id == null
          ? await Api().post('/places/${widget.courtId}/menu', data: r.body)
          : await Api().put('/places/${widget.courtId}/menu/$id', data: r.body);
      if (!mounted) return;
      context.toastSuccess(id == null ? ot('Service added.') : ot('Saved.'));
      Navigator.pop(context, _AppointmentMenuScreenState._rows(res.data));
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not save.')));
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _pickLatest() async {
    final parts = (_latest ?? '10:30').split(':');
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    if (picked == null || !mounted) return;
    setState(() => _latest = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      final res = await Api().delete('/places/${widget.courtId}/menu/${widget.item!['id']}');
      if (!mounted) return;
      context.toastSuccess(ot('Service removed. Bookings already made keep it.'));
      Navigator.pop(context, _AppointmentMenuScreenState._rows(res.data));
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not remove it.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return FormSheet(
      title: widget.item == null ? (widget.visit ? ot('Add a job') : ot('Add a service')) : (widget.visit ? ot('Change the job') : ot('Change the service')),
      submitLabel: _busy ? ot('Saving…') : ot('Save'),
      onSubmit: _busy ? null : _save,
      cancelLabel: ot('Cancel'),
      children: [
        AppTextField(
          controller: _name,
          label: widget.visit ? ot('Job') : ot('Service'),
          hint: widget.visit ? ot('AC service, tap repair…') : ot('Haircut, general service…'),
          maxLength: 60,
        ),
        AppTextField(
          controller: _minutes,
          label: ot('Minutes it takes'),
          helperText: widget.visit ? ot('Shown to customers; it does not change the arrival windows.') : null,
          keyboardType: TextInputType.number,
          inputFormatters: digits,
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final m in const [15, 30, 45, 60, 90, 120])
              ChoiceChip(label: Text(durationWord(m)), selected: _minutes.text == '$m', onSelected: (_) => setState(() => _minutes.text = '$m')),
          ],
        ),
        AppTextField(controller: _price, label: ot('Price (₹)'), keyboardType: TextInputType.number, inputFormatters: digits),
        if (!widget.visit) ...[
          AppTextField(
            controller: _prep,
            label: ot('How to get ready (optional)'),
            hint: ot('12 hours fasting. Water is fine.'),
            helperText: ot('Shown when booking, on the ticket, and the evening before.'),
            maxLength: 200,
            maxLines: 2,
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickLatest,
                  icon: const Icon(Icons.schedule_rounded, size: 18),
                  label: Text(_latest == null ? ot('Book any time of day') : otf('Book by {0}', [clock(DateTime(2000, 1, 1, int.parse(_latest!.split(':')[0]), int.parse(_latest!.split(':')[1])))])),
                ),
              ),
              if (_latest != null) IconButton(tooltip: ot('Any time'), onPressed: () => setState(() => _latest = null), icon: const Icon(Icons.close_rounded)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(ot('For a fasting test, customers can only book early.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(ot('Shown to customers')),
          subtitle: Text(ot('Off: kept on your menu, but customers cannot book it.')),
          value: _active,
          onChanged: (v) => setState(() => _active = v),
        ),
        if (widget.item != null)
          TextButton.icon(
            onPressed: _busy ? null : _remove,
            icon: const Icon(Icons.delete_outline, color: AppColors.error),
            label: Text(ot('Remove from the menu'), style: const TextStyle(color: AppColors.error)),
          ),
      ],
    );
  }
}

/// A salon's or garage's day: each appointment by time, with who, what and the total; mark
/// arrived, done or no-show; call; cancel with a reason; add a phone or walk-in booking;
/// stop or start taking bookings that day.
class AppointmentDayScreen extends StatefulWidget {
  final int courtId;
  final bool canAdd;
  final String? kind;
  const AppointmentDayScreen({super.key, required this.courtId, this.canAdd = true, this.kind});

  @override
  State<AppointmentDayScreen> createState() => _AppointmentDayScreenState();
}

class _AppointmentDayScreenState extends State<AppointmentDayScreen> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  Map<String, dynamic>? _data;
  String? _error;
  int? _busy;

  String get _date => '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final date = _date;
    try {
      final res = await Api().get('/places/${widget.courtId}/appointments', params: {'date': date});
      if (!mounted || date != _date) return;
      setState(() {
        _data = Map<String, dynamic>.from(res.data as Map);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: ot('Could not load the day.')));
    }
  }

  void _move(int days) {
    setState(() {
      _day = _day.add(Duration(days: days));
      _data = null;
    });
    _load();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _day = DateUtils.dateOnly(picked);
      _data = null;
    });
    _load();
  }

  Future<void> _act(int id, Future<void> Function() call, String fail) async {
    setState(() => _busy = id);
    try {
      await call();
      if (!mounted) return;
      HapticFeedback.selectionClick();
      await _load();
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: fail));
    }
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _mark(Map a, String as) => _act(a['id'] as int, () async {
    final res = await Api().post('/appointments/${a['id']}/mark', data: {'as': as});
    if (mounted) context.toastSuccess(ot('${res.data['message'] ?? 'Saved.'}'));
  }, ot('Could not save.'));

  /// A vehicle: the business says when it will be ready; the customer is told.
  Future<void> _readyBy(Map a) async {
    final current = DateTime.tryParse('${a['ready_by'] ?? ''}'.replaceFirst(' ', 'T'));
    final picked = await showTimePicker(
      context: context,
      initialTime: current != null ? TimeOfDay.fromDateTime(current) : const TimeOfDay(hour: 17, minute: 0),
      helpText: ot('Ready by'),
    );
    if (picked == null || !mounted) return;
    await _act(a['id'] as int, () async {
      final res = await Api().post('/appointments/${a['id']}/ready-by', data: {'ready_by': readyByValue(a['start'], picked.hour, picked.minute)});
      if (mounted) context.toastSuccess(ot('${res.data['message'] ?? 'Saved.'}'));
    }, ot('Could not save.'));
  }

  Future<void> _cancel(Map a) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(ot('Cancel this appointment?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(a['source'] == 'app' ? ot('The customer is told, with your reason.') : ot('The time is freed for others.')),
            if (a['source'] == 'app') ...[
              const SizedBox(height: 12),
              AppTextField(controller: reason, label: ot('Reason (optional)'), hint: ot('Power cut, staff away…'), maxLength: 200),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ot('Keep'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(ot('Cancel it'))),
        ],
      ),
    );
    final why = reason.text;
    reason.dispose();
    if (ok != true || !mounted) return;
    await _act(a['id'] as int, () async {
      await Api().post('/appointments/${a['id']}/cancel', data: {'reason': why});
      if (mounted) context.toastSuccess(ot('Appointment cancelled.'));
    }, ot('Could not cancel it.'));
  }

  Future<void> _block(bool stop) => _act(-1, () async {
    if (stop) {
      final next = _day.add(const Duration(days: 1));
      final end = '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')} 00:00:00';
      await Api().post(
        '/blocked-slots',
        data: {'court_id': widget.courtId, 'start_time': '$_date 00:00:00', 'end_time': end, 'reason': ot('Not available'), 'block_kind': 'private_event'},
      );
    } else {
      await Api().delete('/blocked-slots/${_data!['block_id']}');
    }
  }, stop ? ot('Could not stop bookings on this date.') : ot('Could not open this date again.'));

  /// A clinic calls in the next token of a session; the patient is told it is their turn.
  Future<void> _callNext(Map q) => _act(-2, () async {
    final res = await Api().post('/places/${widget.courtId}/tokens/next', data: {'date': _date, 'session': q['no']});
    if (mounted) context.toastSuccess(ot('${res.data['message'] ?? 'Saved.'}'));
  }, ot('Could not call the next token.'));

  /// A patient who walked in: the next token in the session, with their name.
  Future<void> _walkIn(Map q) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(otf('Token {0} for a walk-in', ['${q['next_token']}'])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(controller: name, label: ot('Patient name'), maxLength: 60),
            AppTextField(controller: phone, label: ot('Phone (optional)'), keyboardType: TextInputType.phone, maxLength: 10),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(ot('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(ot('Give token'))),
        ],
      ),
    );
    final who = name.text.trim();
    final tel = phone.text.trim();
    name.dispose();
    phone.dispose();
    if (ok != true || !mounted) return;
    await _act(-2, () async {
      final res = await Api().post('/places/${widget.courtId}/tokens', data: {'date': _date, 'session': q['no'], 'customer_name': who, if (tel.isNotEmpty) 'customer_phone': tel});
      if (mounted) context.toastSuccess(otf('Token {0} given.', ['${((res.data['appointment'] as Map?)?['token'] as Map?)?['no'] ?? ''}']));
    }, ot('Could not give a token.'));
  }

  Widget _queueCard(Map q, bool past) {
    final open = !past && q['state'] != 'closed';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${ot('${q['name']}')} · ${clockRange(q['start'], q['end'])}', style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(queueLine(q, t: ot), style: const TextStyle(color: AppColors.textSecondary)),
            if (open) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy != null ? null : () => _callNext(q),
                      icon: const Icon(Icons.campaign_rounded),
                      label: Text(ot('Call next')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy != null || q['state'] == 'full' ? null : () => _walkIn(q),
                      icon: const Icon(Icons.person_add_alt_rounded),
                      label: Text(ot('Walk-in')),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _add() async {
    final added = await showAppSheet<bool>(
      context: context,
      builder: (_) => PhoneBookingSheet(courtId: widget.courtId, date: _date),
    );
    if (added == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final rows = [
      for (final a in (data?['appointments'] as List? ?? const []))
        if (a is Map) Map<String, dynamic>.from(a),
    ];
    final now = DateTime.now();
    final past = _day.isBefore(DateUtils.dateOnly(now));
    final blocked = data?['blocked'] == true;
    final closed = data?['closed'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(ot('Appointments'))),
      floatingActionButton: widget.canAdd && !past && !blocked && data != null && (data['queues'] as List? ?? const []).isEmpty
          ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: Text(ot('Add a booking')))
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                IconButton(tooltip: ot('Day before'), onPressed: () => _move(-1), icon: const Icon(Icons.chevron_left)),
                Expanded(
                  child: TextButton(
                    onPressed: _pickDay,
                    child: Text(otDay(_day, relative: true), style: AppFonts.display(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                ),
                IconButton(tooltip: ot('Next day'), onPressed: () => _move(1), icon: const Icon(Icons.chevron_right)),
              ],
            ),
          ),
          if (data != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                [
                  data['count'] == 1 ? ot('1 appointment') : otf('{0} appointments', ['${data['count'] ?? 0}']),
                  if ((data['total'] ?? 0) != 0) rupees(data['total']),
                  if ((data['done'] ?? 0) != 0) otf('{0} done', ['${data['done']}']),
                ].join(' · '),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          Expanded(
            child: _error != null
                ? LoadError(message: _error!, onRetry: _load)
                : data == null
                ? const AppLoader()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      children: [
                        if (closed) _note(ot('You are closed on this day of the week. Change it in Business setup.')),
                        if (blocked) _note(ot('You stopped taking bookings on this date.')),
                        for (final q in (data['queues'] as List? ?? const []))
                          if (q is Map) _queueCard(q, past),
                        if (rows.isEmpty && !closed && !blocked)
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              ot('No appointments yet.'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        for (final a in rows) _card(a, now),
                        if (widget.canAdd && !past) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _busy != null ? null : () => _block(!blocked),
                            icon: Icon(blocked ? Icons.event_available_outlined : Icons.block),
                            label: Text(blocked ? ot('Take bookings on this date again') : ot('Stop taking bookings on this date')),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _note(String text) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(12)),
    child: Text(text),
  );

  Widget _card(Map<String, dynamic> a, DateTime now) {
    final start = DateTime.tryParse('${a['start']}'.replaceFirst(' ', 'T'));
    final end = DateTime.tryParse('${a['end']}'.replaceFirst(' ', 'T'));
    final cancelled = a['status'] == 'cancelled';
    final customer = a['customer'] is Map ? a['customer'] as Map : const {};
    final phone = '${customer['phone'] ?? ''}';
    final dropOff = isDropOffBooking(a);
    final mark = attendanceWord(a['attendance'], dropOff: dropOff);
    final pickup = a['pickup'] is Map ? a['pickup'] as Map : null;
    final busy = _busy == a['id'];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  start == null
                      ? ''
                      : a['token'] is Map
                      ? '${otf('Token {0}', ['${(a['token'] as Map)['no']}'])} · ${otf('about {0}', [clock(start)])}'
                      : dropOff
                      ? otf('Drop-off {0}', [clock(start)])
                      : (end == null ? clock(start) : clockRange(start, end)),
                  style: TextStyle(fontWeight: FontWeight.w800, decoration: cancelled ? TextDecoration.lineThrough : null),
                ),
                const Spacer(),
                if (cancelled)
                  Text(
                    ot('Cancelled'),
                    style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700),
                  )
                else if (mark.isNotEmpty)
                  Text(
                    ot(mark),
                    style: TextStyle(color: a['attendance'] == 'no_show' ? AppColors.error : AppColors.secondary, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [customer['name'] ?? ot('Customer'), if (a['source'] == 'business') ot('By phone or walk-in')].join(' · '),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text([a['services'], rupees(a['total'])].where((s) => '$s'.isNotEmpty).join(' · '), style: const TextStyle(color: AppColors.textSecondary)),
            if ('${a['note'] ?? ''}'.trim().isNotEmpty)
              Text(
                '“${a['note']}”',
                style: const TextStyle(fontStyle: FontStyle.italic, color: AppColors.textSecondary),
              ),
            if (withPerson(a, t: ot) != null) Text(withPerson(a, t: ot)!, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (dropOff && !cancelled) Text(readyByLine(a, t: ot), style: const TextStyle(fontWeight: FontWeight.w600)),
            if (pickup != null)
              Text(
                [otf('Pick up from {0}', [pickup['address']]), if (pickup['drop'] == true) ot('drop back when ready')].join(' · '),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            Wrap(
              spacing: 4,
              children: [
                if (pickup != null)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${pickup['address']}')}'), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.near_me_outlined, size: 18),
                    label: Text(ot('Directions')),
                  ),
                if (widget.canAdd && dropOff && !cancelled && a['attendance'] != 'done')
                  TextButton(onPressed: busy ? null : () => _readyBy(a), child: Text(ot(a['ready_set'] == true ? 'Change ready-by' : 'Set ready-by'))),
                if (phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: Text(ot('Call')),
                  ),
                if (widget.canAdd)
                  for (final m in marksNow(a, now)) TextButton(onPressed: busy ? null : () => _mark(a, m), child: Text(ot(attendanceWord(m, dropOff: dropOff)))),
                if (widget.canAdd && a['can_cancel'] == true)
                  TextButton(
                    onPressed: busy ? null : () => _cancel(a),
                    child: Text(ot('Cancel'), style: const TextStyle(color: AppColors.error)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A booking the business takes by phone or for a walk-in: the services, a free time on the
/// day (from now for today), the customer's name and number. Pops true once added.
class PhoneBookingSheet extends StatefulWidget {
  final int courtId;
  final String date;
  const PhoneBookingSheet({super.key, required this.courtId, required this.date});

  @override
  State<PhoneBookingSheet> createState() => _PhoneBookingSheetState();
}

class _PhoneBookingSheetState extends State<PhoneBookingSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _note = TextEditingController();
  List<Map<String, dynamic>> _menu = const [];
  final List<int> _picked = [];
  Object? _slots;
  String? _time;
  bool _busy = false;
  bool _loadingTimes = false;

  @override
  void initState() {
    super.initState();
    _loadMenu();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMenu() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/menu');
      if (!mounted) return;
      setState(
        () => _menu = [
          for (final m in _AppointmentMenuScreenState._rows(res.data))
            if (m['active'] == true) m,
        ],
      );
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not load the menu.')));
    }
  }

  Future<void> _loadTimes() async {
    if (_picked.isEmpty) {
      setState(() => _slots = null);
      return;
    }
    final ids = _picked.join(',');
    setState(() => _loadingTimes = true);
    try {
      final res = await Api().get('/places/${widget.courtId}/slots', params: {'date': widget.date, 'services': ids});
      if (!mounted || ids != _picked.join(',')) return;
      setState(() {
        _slots = res.data;
        if (!freeTimes(_slots).contains(_time)) _time = null;
        _loadingTimes = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loadingTimes = false);
        context.toastError(Api.failureMessage(e, fallback: ot('Could not load the times.')));
      }
    }
  }

  Future<void> _save() async {
    final r = phoneBookingBody(date: widget.date, time: _time, serviceIds: _picked, name: _name.text, phone: _phone.text, note: _note.text);
    if (r.error != null) {
      context.toastError(ot(r.error!));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api().post('/places/${widget.courtId}/appointments', data: r.body);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess(ot('Booking added.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not add the booking.')));
        setState(() => _busy = false);
        _loadTimes();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final times = freeTimes(_slots);
    final reason = noTimesReason(_slots);
    final minutes = _menu.where((m) => _picked.contains(m['id'])).fold<int>(0, (s, m) => s + ((m['minutes'] as num?)?.toInt() ?? 0));
    final total = _menu.where((m) => _picked.contains(m['id'])).fold<num>(0, (s, m) => s + ((m['price'] as num?) ?? 0));
    return FormSheet(
      title: ot('Add a booking'),
      subtitle: '${otDay(DateTime.parse(widget.date), relative: true)} · ${ot('By phone or walk-in')}',
      submitLabel: _busy ? ot('Saving…') : ot('Add booking'),
      onSubmit: _busy ? null : _save,
      cancelLabel: ot('Cancel'),
      children: [
        Text(ot('Services'), style: const TextStyle(fontWeight: FontWeight.w700)),
        if (_menu.isEmpty) Text(ot('Add services to your menu first.'), style: const TextStyle(color: AppColors.textSecondary)),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in _menu)
              ChoiceChip(
                label: Text('${m['name']} · ${durationWord(m['minutes'])}'),
                selected: _picked.contains(m['id']),
                onSelected: (on) {
                  setState(() => on ? _picked.add(m['id'] as int) : _picked.remove(m['id']));
                  _loadTimes();
                },
              ),
          ],
        ),
        if (_picked.isNotEmpty) Text('${durationWord(minutes)} · ${rupees(total)}', style: const TextStyle(color: AppColors.textSecondary)),
        if (_picked.isNotEmpty) ...[
          Text(ot('Time'), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (_loadingTimes)
            const LinearProgressIndicator()
          else if (reason != null)
            Text(ot(reason), style: const TextStyle(color: AppColors.textSecondary))
          else if (times.isEmpty)
            Text(ot('Every chair is taken for this length today.'), style: const TextStyle(color: AppColors.textSecondary))
          else
            for (final (part, list) in timeGroups(times)) ...[
              Text(ot(part), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final t in list) ChoiceChip(label: Text(clock(t)), selected: _time == t, onSelected: (_) => setState(() => _time = t))],
              ),
            ],
        ],
        AppTextField(controller: _name, label: ot("Customer's name"), maxLength: 60),
        PhoneField(controller: _phone, label: ot('Mobile number (optional)')),
        AppTextField(controller: _note, label: ot('Notes (optional)'), hint: ot('Vehicle number, style, anything agreed'), maxLines: 2, maxLength: 300),
      ],
    );
  }
}
