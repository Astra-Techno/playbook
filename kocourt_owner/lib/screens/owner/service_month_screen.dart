import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'owner_copy.dart';
import 'place_fields.dart';

/// The month at a business priced per job (a caterer, a photographer…): each date shows
/// how many events are on and whether there is room for more. Tap a date to see each event
/// (customer, times, where), open quotes, and to stop or start taking work that day.
class ServiceMonthScreen extends StatefulWidget {
  final int courtId;
  final bool canBlock;
  const ServiceMonthScreen({super.key, required this.courtId, this.canBlock = true});

  @override
  State<ServiceMonthScreen> createState() => _ServiceMonthScreenState();
}

class _ServiceMonthScreenState extends State<ServiceMonthScreen> {
  late String _month;
  Map<String, Map<String, dynamic>> _days = const {};
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api().get('/places/${widget.courtId}/diary', params: {'month': _month});
      if (!mounted) return;
      setState(() {
        _days = daysByDate(res.data);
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

  static Color stateColor(String state) => switch (state) {
    'free' => AppColors.secondary,
    'some' => AppColors.accentDark,
    'full' => AppColors.ownerPrimary,
    'blocked' => AppColors.textMuted,
    _ => AppColors.textDisabled,
  };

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
                  Row(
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
                  ),
                  if (_loading && _days.isEmpty) const Padding(padding: EdgeInsets.all(32), child: AppLoader()),
                  if (_days.isNotEmpty)
                    for (final week in monthWeeks(_month))
                      Row(children: [for (final d in week) Expanded(child: d == null ? const SizedBox(height: 64) : _cell(d))]),
                  const SizedBox(height: 12),
                  _legend(),
                ],
              ),
            ),
    );
  }

  Widget _cell(String date) {
    final day = _days[date];
    final state = serviceDayState(day);
    final events = (day?['events'] as List? ?? const []).length;
    final today = DateTime.now();
    final isToday = date == '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    return Semantics(
      button: true,
      label: '${otDay(DateTime.parse(date), relative: false)}, ${ot(serviceDayWord(state))}',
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
              if (events > 0)
                Text(
                  '$events',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: stateColor(state)),
                )
              else
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: stateColor(state), shape: BoxShape.circle),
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
      for (final s in ['free', 'some', 'full', 'blocked'])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: stateColor(s), shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(ot(serviceDayWord(s)), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      Text(ot('A number is how many events are on that day.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
    ],
  );

  Future<void> _openDay(String date) async {
    final changed = await showAppSheet<bool>(
      context: context,
      builder: (_) => _ServiceDaySheet(courtId: widget.courtId, date: date, day: _days[date]!, canBlock: widget.canBlock),
    );
    if (changed == true) _load();
  }
}

class _ServiceDaySheet extends StatefulWidget {
  final int courtId;
  final String date;
  final Map<String, dynamic> day;
  final bool canBlock;
  const _ServiceDaySheet({required this.courtId, required this.date, required this.day, required this.canBlock});

  @override
  State<_ServiceDaySheet> createState() => _ServiceDaySheetState();
}

class _ServiceDaySheetState extends State<_ServiceDaySheet> {
  bool _busy = false;

  List<Map<String, dynamic>> _rows(String key) => [
    for (final r in (widget.day[key] as List? ?? const []))
      if (r is Map) Map<String, dynamic>.from(r),
  ];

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

  /// The whole date, midnight to midnight: no new enquiries or quotes for it.
  Future<void> _block() => _run(() async {
    final next = DateTime.parse(widget.date).add(const Duration(days: 1));
    final end = '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')} 00:00:00';
    await Api().post(
      '/blocked-slots',
      data: {
        'court_id': widget.courtId,
        'start_time': '${widget.date} 00:00:00',
        'end_time': end,
        'reason': ot('Not available'),
        'block_kind': 'private_event',
      },
    );
  }, ot('Could not stop work on this date.'));

  Future<void> _unblock(int id) => _run(() async {
    await Api().delete('/blocked-slots/$id');
  }, ot('Could not open this date again.'));

  @override
  Widget build(BuildContext context) {
    final events = _rows('events');
    final quotes = _rows('quotes');
    final block = widget.day['block'] is Map ? Map<String, dynamic>.from(widget.day['block']) : null;
    final status = '${widget.day['status']}';
    final left = widget.day['left'];
    final muted = const TextStyle(fontSize: 13, color: AppColors.textSecondary);
    return Flexible(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(otDay(DateTime.parse(widget.date)), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              status == 'past'
                  ? ot('Past')
                  : block != null
                  ? ot('You are not taking work on this date.')
                  : left is num && left > 0
                  ? otf('Room for {0} more at the busiest time', [left])
                  : ot('Fully booked'),
              style: muted,
            ),
            const SizedBox(height: 12),
            if (events.isEmpty && quotes.isEmpty) Text(ot('Nothing booked on this date.'), style: muted),
            for (final e in events) _event(e),
            for (final q in quotes)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const Icon(Icons.hourglass_top_rounded, color: AppColors.accentDark),
                  title: Text(otf('Held for {0}’s quote ({1})', [q['customer'] ?? ot('Customer'), q['event_type'] ?? ''])),
                  subtitle: Text(eventHours(q['start'], q['end'], nextDay: ot('next day'))),
                ),
              ),
            if (widget.canBlock && status != 'past') ...[
              const SizedBox(height: 8),
              if (block != null)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _unblock(block['id'] as int),
                  icon: const Icon(Icons.lock_open_rounded),
                  label: Text(ot('Take work on this date again')),
                )
              else
                OutlinedButton.icon(onPressed: _busy ? null : _block, icon: const Icon(Icons.block_rounded), label: Text(ot('Stop taking work on this date'))),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _event(Map<String, dynamic> e) {
    final phone = '${e['phone'] ?? ''}';
    final venue = '${e['venue'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                '${e['customer'] ?? ot('Customer')}',
                if ('${e['event_type'] ?? ''}'.trim().isNotEmpty) '${e['event_type']}',
                if (e['guests'] != null) otf('{0} guests', [e['guests']]),
              ].join(' · '),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              eventHours(e['start'], e['end'], nextDay: ot('next day')),
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            if (venue.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(AppIcons.mapPin, size: 14, color: AppColors.textSecondary),
                    const SizedBox(width: 4),
                    Expanded(child: Text(venue, style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
            Text(
              e['source'] == 'diary' ? ot('From your diary') : ot('Booked in the app'),
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            if (phone.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                  icon: const Icon(Icons.call_outlined, size: 18),
                  label: Text(ot('Call')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
