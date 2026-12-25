import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'owner_copy.dart';
import 'place_fields.dart';
import 'walk_in_fields.dart' show spaceRows;

/// The month at a hall, farm house or studio: each date shows whether its sessions are
/// free, partly taken or full. Tap a date to see who has each session, add a booking from
/// the diary, or block a session.
class PlaceMonthScreen extends StatefulWidget {
  final int courtId;
  final bool canAdd;
  const PlaceMonthScreen({super.key, required this.courtId, this.canAdd = true});

  @override
  State<PlaceMonthScreen> createState() => _PlaceMonthScreenState();
}

class _PlaceMonthScreenState extends State<PlaceMonthScreen> {
  late String _month;
  Map<String, Map<String, dynamic>> _days = const {};
  List<Map<String, dynamic>> _spaces = const [];
  List<Map<String, dynamic>> _sessions = const [];
  int? _space;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _loadSetup();
  }

  Future<void> _loadSetup() async {
    try {
      final res = await Api().get('/sub-courts', params: {'court_id': widget.courtId});
      _spaces = spaceRows(res.data);
      if (_spaces.length > 1) _space ??= _spaces.first['id'] as int?;
    } catch (_) {
      _spaces = const []; // the month still loads for the whole place
    }
    await _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api().get('/places/${widget.courtId}/diary', params: {'month': _month, if (_space != null) 'sub_court_id': _space});
      if (!mounted) return;
      final days = daysByDate(res.data);
      final first = days.values.isEmpty ? null : days.values.first['sessions'];
      setState(() {
        _days = days;
        _sessions = [
          for (final s in (first is List ? first : const []))
            if (s is Map) {'id': s['session_id'], 'name': s['name']},
        ];
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = Api.failureMessage(e, fallback: ot('Could not load the calendar.'));
          _loading = false;
        });
      }
    }
  }

  void _shift(int by) {
    setState(() => _month = shiftMonth(_month, by));
    _load();
  }

  DateTime get _monthDate {
    final p = _month.split('-');
    return DateTime(int.parse(p[0]), int.parse(p[1]));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(ot('Month calendar'))),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                children: [
                  if (_spaces.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final s in _spaces)
                            ChoiceChip(
                              label: Text('${s['name']}'),
                              selected: _space == s['id'],
                              onSelected: (_) {
                                setState(() => _space = s['id'] as int?);
                                _load();
                              },
                            ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      IconButton(tooltip: ot('Previous month'), onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
                      Expanded(
                        child: Text(
                          otMonthYear(_monthDate),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(tooltip: ot('Next month'), onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _weekdays(),
                  if (_loading && _days.isEmpty) const Padding(padding: EdgeInsets.all(32), child: AppLoader()),
                  if (!_loading && _sessions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(ot('Add sessions in Place setup to see the calendar.'), textAlign: TextAlign.center),
                    ),
                  if (_sessions.isNotEmpty)
                    for (final week in monthWeeks(_month)) _week(week),
                  const SizedBox(height: 12),
                  _legend(),
                ],
              ),
            ),
    );
  }

  Widget _weekdays() => Row(
    children: [
      for (final d in mondayFirst(otWeekdayLetters()))
        Expanded(
          child: Text(
            d,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
    ],
  );

  Widget _week(List<String?> week) => Row(children: [for (final d in week) Expanded(child: d == null ? const SizedBox(height: 64) : _cell(d))]);

  static Color stateColor(String status) => switch (status) {
    'free' => AppColors.secondary,
    'booked' => AppColors.ownerPrimary,
    'held' => AppColors.accentDark,
    'blocked' => AppColors.textMuted,
    _ => AppColors.textDisabled,
  };

  Widget _cell(String date) {
    final day = _days[date];
    final sessions = [
      for (final s in (day?['sessions'] as List? ?? const []))
        if (s is Map) s,
    ];
    final state = dayState(day);
    final today = DateTime.now();
    final isToday = date == '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    return Semantics(
      button: true,
      label: '${otDay(DateTime.parse(date), relative: false)}, ${ot(dayWord(state))}',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: day == null ? null : () => _openDay(date),
        child: Container(
          height: 64,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: state == 'full' ? AppColors.ownerPrimary.withValues(alpha: 0.08) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: isToday ? AppColors.ownerPrimary : AppColors.border, width: isToday ? 2 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${int.parse(date.substring(8))}',
                style: TextStyle(fontWeight: FontWeight.w700, color: state == 'past' ? AppColors.textMuted : AppColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final s in sessions)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(color: stateColor('${s['status']}'), shape: BoxShape.circle),
                    ),
                ],
              ),
              if (sessions.any((s) => s['label'] != null && s['status'] == 'free'))
                const Padding(
                  padding: EdgeInsets.only(top: 3),
                  child: Icon(Icons.star_rounded, size: 10, color: AppColors.accentDark),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _legend() => Wrap(
    spacing: 14,
    runSpacing: 6,
    alignment: WrapAlignment.center,
    children: [
      for (final s in ['free', 'booked', 'held', 'blocked'])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: stateColor(s), shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(ot(statusWord(s)), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 12, color: AppColors.accentDark),
          const SizedBox(width: 4),
          Text(ot('Special-date rate'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
      ),
    ],
  );

  Future<void> _openDay(String date) async {
    final changed = await showAppSheet<bool>(
      context: context,
      builder: (_) => _DaySheet(courtId: widget.courtId, date: date, day: _days[date]!, spaceId: _space, canAdd: widget.canAdd),
    );
    if (changed == true) _load();
  }
}

class _DaySheet extends StatefulWidget {
  final int courtId;
  final String date;
  final Map<String, dynamic> day;
  final int? spaceId;
  final bool canAdd;
  const _DaySheet({required this.courtId, required this.date, required this.day, required this.spaceId, required this.canAdd});

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  bool _busy = false;

  List<Map<String, dynamic>> get _sessions => [
    for (final s in (widget.day['sessions'] as List? ?? const []))
      if (s is Map) Map<String, dynamic>.from(s),
  ];

  DateTime get _date => DateTime.parse(widget.date);

  Future<void> _run(Future<void> Function() action, String fail) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: fail));
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _block(Map<String, dynamic> s) => _run(() async {
    await Api().post(
      '/blocked-slots',
      data: {
        'court_id': widget.courtId,
        if (widget.spaceId != null) 'sub_court_id': widget.spaceId,
        'start_time': s['start'],
        'end_time': s['end'],
        'reason': ot('Not available'),
        'block_kind': 'private_event',
      },
    );
  }, ot('Could not block the session.'));

  Future<void> _unblock(Map<String, dynamic> s) => _run(() async {
    await Api().delete('/blocked-slots/${s['block']['id']}');
  }, ot('Could not unblock the session.'));

  Future<void> _removeDiary(Map<String, dynamic> s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ot('Remove this booking?')),
        content: Text(ot('Every session of this booking is freed. Return any advance yourself.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ot('Keep'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ot('Remove'))),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await Api().post('/places/${widget.courtId}/diary/${s['booking']['group']}/cancel');
    }, ot('Could not remove the booking.'));
  }

  Future<void> _add(List<int> preselected) async {
    final added = await showAppSheet<bool>(
      context: context,
      builder: (_) => DiarySheet(courtId: widget.courtId, date: widget.date, sessions: _sessions, preselected: preselected, spaceId: widget.spaceId),
    );
    if (added == true && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final free = _sessions.where((s) => s['status'] == 'free').toList();
    return Flexible(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(otDay(_date), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            for (final s in _sessions) _sessionCard(s),
            if (widget.canAdd && free.isNotEmpty) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : () => _add([for (final s in free) s['session_id'] as int]),
                icon: const Icon(Icons.add),
                label: Text(ot('Add a booking from your diary')),
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _sessionCard(Map<String, dynamic> s) {
    final status = '${s['status']}';
    final booking = s['booking'] is Map ? Map<String, dynamic>.from(s['booking']) : null;
    final quote = s['quote'] is Map ? Map<String, dynamic>.from(s['quote']) : null;
    final phone = '${booking?['phone'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: _PlaceMonthScreenState.stateColor(status), shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(
                  ot(statusWord(status)),
                  style: TextStyle(color: _PlaceMonthScreenState.stateColor(status), fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${clockRange(s['start'], s['end'])} · ${inr(s['price'])}${s['label'] != null ? ' · ${s['label']}' : ''}',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            if (booking != null) ...[
              const SizedBox(height: 8),
              Text(
                [
                  '${booking['customer'] ?? ot('Customer')}',
                  if ('${booking['event_type'] ?? ''}'.trim().isNotEmpty) '${booking['event_type']}',
                  if (booking['guests'] != null) otf('{0} guests', [booking['guests']]),
                ].join(' · '),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                booking['source'] == 'diary' ? ot('From your diary') : ot('Booked in the app'),
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
            if (quote != null) ...[
              const SizedBox(height: 8),
              Text(
                otf('Held for {0}’s quote ({1})', [quote['customer'] ?? ot('Customer'), quote['event_type'] ?? '']),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(otf('Until {0}', ['${quote['expires_at']}'.substring(0, 16)]), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
            if (widget.canAdd)
              Wrap(
                spacing: 8,
                children: [
                  if (phone.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                      icon: const Icon(Icons.call_outlined, size: 18),
                      label: Text(ot('Call')),
                    ),
                  if (booking != null && booking['source'] == 'diary')
                    TextButton.icon(
                      onPressed: _busy ? null : () => _removeDiary(s),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(ot('Remove')),
                    ),
                  if (status == 'free') ...[
                    TextButton.icon(
                      onPressed: _busy ? null : () => _add([s['session_id'] as int]),
                      icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                      label: Text(ot('Add booking')),
                    ),
                    TextButton.icon(onPressed: _busy ? null : () => _block(s), icon: const Icon(Icons.block, size: 18), label: Text(ot('Block'))),
                  ],
                  if (s['block'] is Map)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _unblock(s),
                      icon: const Icon(Icons.lock_open_outlined, size: 18),
                      label: Text(ot('Unblock')),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A booking the venue already has: from its paper diary, a phone call or a walk-in.
class DiarySheet extends StatefulWidget {
  final int courtId;
  final String date;
  final List<Map<String, dynamic>> sessions;
  final List<int> preselected;
  final int? spaceId;
  const DiarySheet({super.key, required this.courtId, required this.date, required this.sessions, required this.preselected, this.spaceId});

  @override
  State<DiarySheet> createState() => _DiarySheetState();
}

class _DiarySheetState extends State<DiarySheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _event = TextEditingController();
  final _guests = TextEditingController();
  final _total = TextEditingController();
  final _advance = TextEditingController();
  final _notes = TextEditingController();
  late final Set<int> _chosen = {...widget.preselected};
  String? _method;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _total.text = '${_listedTotal()}';
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _event, _guests, _total, _advance, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  int _listedTotal() => widget.sessions.where((s) => _chosen.contains(s['session_id'])).fold<num>(0, (sum, s) => sum + ((s['price'] as num?) ?? 0)).round();

  Future<void> _save() async {
    final r = diaryBody(
      date: widget.date,
      sessionIds: [
        for (final s in widget.sessions)
          if (_chosen.contains(s['session_id'])) s['session_id'] as int,
      ],
      spaceId: widget.spaceId,
      name: _name.text,
      phone: _phone.text,
      event: _event.text,
      guests: _guests.text,
      total: _total.text,
      advance: _advance.text,
      method: _method,
      notes: _notes.text,
    );
    if (r.error != null) {
      context.toastError(ot(r.error!));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api().post('/places/${widget.courtId}/diary', data: r.body);
      if (!mounted) return;
      context.toastSuccess(ot('Booking added to the calendar.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not add the booking.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final free = widget.sessions.where((s) => s['status'] == 'free').toList();
    return FormSheet(
      title: ot('Add a booking from your diary'),
      subtitle: otDay(DateTime.parse(widget.date)),
      submitLabel: _busy ? ot('Saving…') : ot('Add booking'),
      cancelLabel: ot('Cancel'),
      onSubmit: _busy ? null : _save,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final s in free)
              FilterChip(
                label: Text('${s['name']} · ${inr(s['price'])}'),
                selected: _chosen.contains(s['session_id']),
                onSelected: (on) => setState(() {
                  on ? _chosen.add(s['session_id'] as int) : _chosen.remove(s['session_id']);
                  _total.text = '${_listedTotal()}';
                }),
              ),
          ],
        ),
        AppTextField(controller: _name, label: ot('Customer’s name')),
        PhoneField(controller: _phone, label: ot('Mobile number (optional)')),
        AppTextField(controller: _event, label: ot('Event'), hint: ot('Wedding, reception, birthday')),
        AppTextField(
          controller: _guests,
          label: ot('Guests (optional)'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        AppTextField(
          controller: _total,
          label: ot('Total agreed (₹)'),
          helperText: ot('Change it to the price you agreed'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        AppTextField(
          controller: _advance,
          label: ot('Advance received (₹)'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) => setState(() {}),
        ),
        if ((num.tryParse(_advance.text) ?? 0) > 0)
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(label: Text(ot('Cash')), selected: _method == 'cash', onSelected: (_) => setState(() => _method = 'cash')),
              ChoiceChip(label: Text(ot('UPI')), selected: _method == 'external_upi', onSelected: (_) => setState(() => _method = 'external_upi')),
            ],
          ),
        AppTextField(controller: _notes, label: ot('Notes (optional)'), maxLines: 2, maxLength: 300),
      ],
    );
  }
}
