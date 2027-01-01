import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'owner_copy.dart';
import 'visit_fields.dart';

List<Map<String, dynamic>> _menuRows(Object? reply) {
  final list = reply is Map ? reply['menu'] : null;
  return [
    for (final m in (list is List ? list : const []))
      if (m is Map && m['active'] == true) Map<String, dynamic>.from(m),
  ];
}

/// A home service's day: each visit by arrival window, with who, where (with a map), what
/// and the total; mark on the way (the customer is told), done or no one home; call; cancel
/// with a reason; add a visit taken by phone; stop or start taking bookings that day.
class VisitDayScreen extends StatefulWidget {
  final int courtId;
  final bool canAdd;
  const VisitDayScreen({super.key, required this.courtId, this.canAdd = true});

  @override
  State<VisitDayScreen> createState() => _VisitDayScreenState();
}

class _VisitDayScreenState extends State<VisitDayScreen> {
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
      final res = await Api().get('/places/${widget.courtId}/visits', params: {'date': date});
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

  Future<void> _mark(Map v, String as) => _act(v['id'] as int, () async {
    final res = await Api().post('/visits/${v['id']}/mark', data: {'as': as});
    if (mounted) context.toastSuccess(ot('${res.data['message'] ?? 'Saved.'}'));
  }, ot('Could not save.'));

  Future<void> _cancel(Map v) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(ot('Cancel this visit?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(v['source'] == 'app' ? ot('The customer is told, with your reason.') : ot('The window is freed for others.')),
            if (v['source'] == 'app') ...[
              const SizedBox(height: 12),
              AppTextField(controller: reason, label: ot('Reason (optional)'), hint: ot('Technician unwell, part not in stock…'), maxLength: 200),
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
    await _act(v['id'] as int, () async {
      await Api().post('/visits/${v['id']}/cancel', data: {'reason': why});
      if (mounted) context.toastSuccess(ot('Visit cancelled.'));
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

  Future<void> _add() async {
    final added = await showAppSheet<bool>(
      context: context,
      builder: (_) => PhoneVisitSheet(courtId: widget.courtId, date: _date),
    );
    if (added == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final rows = [
      for (final v in (data?['visits'] as List? ?? const []))
        if (v is Map) Map<String, dynamic>.from(v),
    ];
    final now = DateTime.now();
    final past = _day.isBefore(DateUtils.dateOnly(now));
    final blocked = data?['blocked'] == true;
    final closed = data?['closed'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(ot('Visits'))),
      floatingActionButton: widget.canAdd && !past && !blocked && data != null
          ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: Text(ot('Add a visit')))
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
                  data['count'] == 1 ? ot('1 visit') : otf('{0} visits', ['${data['count'] ?? 0}']),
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
                        if (rows.isEmpty && !closed && !blocked)
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              ot('No visits yet.'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        for (final v in rows) _card(v, now),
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

  Widget _card(Map<String, dynamic> v, DateTime now) {
    final start = DateTime.tryParse('${v['start']}'.replaceFirst(' ', 'T'));
    final end = DateTime.tryParse('${v['end']}'.replaceFirst(' ', 'T'));
    final cancelled = v['status'] == 'cancelled';
    final customer = v['customer'] is Map ? v['customer'] as Map : const {};
    final phone = '${customer['phone'] ?? ''}';
    final mark = visitMarkWord(v['attendance']);
    final busy = _busy == v['id'];
    final address = '${v['address'] ?? ''}'.trim();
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
                  start == null ? '' : (end == null ? clock(start) : clockRange(start, end)),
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
                    style: TextStyle(color: v['attendance'] == 'no_access' ? AppColors.error : AppColors.secondary, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [customer['name'] ?? ot('Customer'), if (v['source'] == 'business') ot('By phone')].join(' · '),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text([v['services'], rupees(v['total'])].where((s) => '$s'.isNotEmpty).join(' · '), style: const TextStyle(color: AppColors.textSecondary)),
            if (visitTags(v, t: ot).isNotEmpty)
              Text(visitTags(v, t: ot).join(' · '), style: TextStyle(fontWeight: FontWeight.w700, color: v['urgent'] == true ? AppColors.error : AppColors.textPrimary)),
            if (address.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.place_outlined, size: 16, color: AppColors.textSecondary),
                    const SizedBox(width: 4),
                    Expanded(child: Text(address)),
                  ],
                ),
              ),
            if ('${v['note'] ?? ''}'.trim().isNotEmpty)
              Text(
                '“${v['note']}”',
                style: const TextStyle(fontStyle: FontStyle.italic, color: AppColors.textSecondary),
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
                if (!cancelled && (address.isNotEmpty || v['lat'] != null))
                  TextButton.icon(
                    onPressed: () => launchUrl(visitMapLink(v), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: Text(ot('Map')),
                  ),
                if (widget.canAdd)
                  for (final m in visitMarksNow(v, now)) TextButton(onPressed: busy ? null : () => _mark(v, m), child: Text(ot(visitMarkWord(m)))),
                if (widget.canAdd && v['can_cancel'] == true)
                  TextButton(
                    onPressed: busy ? null : () => _cancel(v),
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

/// A visit the business takes by phone: the jobs, an arrival window with room on the day
/// (including the one under way today), the address, the customer's name and number. Pops
/// true once added.
class PhoneVisitSheet extends StatefulWidget {
  final int courtId;
  final String date;
  const PhoneVisitSheet({super.key, required this.courtId, required this.date});

  @override
  State<PhoneVisitSheet> createState() => _PhoneVisitSheetState();
}

class _PhoneVisitSheetState extends State<PhoneVisitSheet> {
  final _address = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _note = TextEditingController();
  List<Map<String, dynamic>> _menu = const [];
  final List<int> _picked = [];
  Object? _windows;
  String? _window;
  bool _busy = false;
  bool _loadingWindows = false;

  @override
  void initState() {
    super.initState();
    _loadMenu();
  }

  @override
  void dispose() {
    for (final c in [_address, _name, _phone, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMenu() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/menu');
      if (mounted) setState(() => _menu = _menuRows(res.data));
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not load the menu.')));
    }
  }

  Future<void> _loadWindows() async {
    if (_picked.isEmpty) {
      setState(() => _windows = null);
      return;
    }
    final ids = _picked.join(',');
    setState(() => _loadingWindows = true);
    try {
      final res = await Api().get('/places/${widget.courtId}/windows', params: {'date': widget.date, 'services': ids});
      if (!mounted || ids != _picked.join(',')) return;
      setState(() {
        _windows = res.data;
        if (!freeWindows(_windows).any((w) => w.$1 == _window)) _window = null;
        _loadingWindows = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loadingWindows = false);
        context.toastError(Api.failureMessage(e, fallback: ot('Could not load the windows.')));
      }
    }
  }

  Future<void> _save() async {
    final r = phoneVisitBody(
      date: widget.date,
      window: _window,
      serviceIds: _picked,
      address: _address.text,
      name: _name.text,
      phone: _phone.text,
      note: _note.text,
    );
    if (r.error != null) {
      context.toastError(ot(r.error!));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api().post('/places/${widget.courtId}/visits', data: r.body);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess(ot('Visit added.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: ot('Could not add the visit.')));
        setState(() => _busy = false);
        _loadWindows();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final windows = freeWindows(_windows);
    final reason = noWindowsReason(_windows);
    final total = _menu.where((m) => _picked.contains(m['id'])).fold<num>(0, (s, m) => s + ((m['price'] as num?) ?? 0));
    return FormSheet(
      title: ot('Add a visit'),
      subtitle: '${otDay(DateTime.parse(widget.date), relative: true)} · ${ot('By phone')}',
      submitLabel: _busy ? ot('Saving…') : ot('Add visit'),
      onSubmit: _busy ? null : _save,
      cancelLabel: ot('Cancel'),
      children: [
        Text(ot('Jobs'), style: const TextStyle(fontWeight: FontWeight.w700)),
        if (_menu.isEmpty) Text(ot('Add jobs to your menu first.'), style: const TextStyle(color: AppColors.textSecondary)),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in _menu)
              ChoiceChip(
                label: Text('${m['name']} · ${rupees(m['price'])}'),
                selected: _picked.contains(m['id']),
                onSelected: (on) {
                  setState(() => on ? _picked.add(m['id'] as int) : _picked.remove(m['id']));
                  _loadWindows();
                },
              ),
          ],
        ),
        if (_picked.isNotEmpty) Text(rupees(total), style: const TextStyle(color: AppColors.textSecondary)),
        if (_picked.isNotEmpty) ...[
          Text(ot('Arrival window'), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (_loadingWindows)
            const LinearProgressIndicator()
          else if (reason != null)
            Text(ot(reason), style: const TextStyle(color: AppColors.textSecondary))
          else if (windows.isEmpty)
            Text(ot('Every window is full on this day.'), style: const TextStyle(color: AppColors.textSecondary))
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (from, to) in windows)
                  ChoiceChip(label: Text(clockRange(from, to)), selected: _window == from, onSelected: (_) => setState(() => _window = from)),
              ],
            ),
        ],
        AppTextField(controller: _address, label: ot('Address'), hint: ot('House, street, area, landmark'), maxLines: 2, maxLength: 200),
        AppTextField(controller: _name, label: ot("Customer's name"), maxLength: 60),
        PhoneField(controller: _phone, label: ot('Mobile number (optional)')),
        AppTextField(controller: _note, label: ot('Notes (optional)'), hint: ot('AC make, floor, anything agreed'), maxLines: 2, maxLength: 300),
      ],
    );
  }
}
