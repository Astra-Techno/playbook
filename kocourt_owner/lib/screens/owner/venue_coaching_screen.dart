import 'package:dio/dio.dart' show Response;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../widgets/tab_status.dart';
import 'coaching_fields.dart';
import 'owner_copy.dart';

class VenueCoachingScreen extends StatefulWidget {
  final int courtId;
  const VenueCoachingScreen({super.key, required this.courtId});

  @override
  State<VenueCoachingScreen> createState() => _VenueCoachingScreenState();
}

class _VenueCoachingScreenState extends State<VenueCoachingScreen> {
  bool _loading = true;
  bool _acting = false;
  String? _error;
  List<Map<String, dynamic>> _sessions = const [];

  List<Map<String, dynamic>> _spaces = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _loadSpaces();
  }

  /// The courts of this venue, so a class can take one court instead of the whole venue.
  Future<void> _loadSpaces() async {
    try {
      final res = await Api().get('/sub-courts', params: {'court_id': widget.courtId});
      final rows = res.data is Map ? (res.data['sub_courts'] ?? res.data['records']) : res.data;
      if (rows is List && mounted) {
        setState(() => _spaces = rows.whereType<Map>().map((r) => Map<String, dynamic>.from(r)).toList());
      }
    } catch (_) {
      // Without the list a class takes the whole venue, as before.
    }
  }

  Future<void> _load() async {
    String? error;
    var sessions = _sessions;
    try {
      final res = await Api().get('/courts/${widget.courtId}/coaching');
      sessions = coachingRows(res.data);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: 'Could not load classes.');
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (error == null) _sessions = sessions;
      _loading = false;
    });
  }

  /// Date then time picker. Returns the `YYYY-MM-DD HH:MM:00` form the API expects.
  Future<String?> _pickWhen(String current, String fallback) async {
    final now = DateTime.now();
    final seed = DateTime.tryParse(current) ?? DateTime.tryParse(fallback) ?? now;
    final date = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      initialDate: seed.isBefore(now) ? now : seed,
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(seed));
    if (time == null) return null;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} ${two(time.hour)}:${two(time.minute)}:00';
  }

  String _whenLabel(String value) {
    final when = DateTime.tryParse(value);
    return when == null ? '' : '${friendlyDay(when)} · ${clock(when)}';
  }

  Future<void> _addClass() async {
    final title = TextEditingController();
    final instructor = TextEditingController();
    final capacity = TextEditingController(text: '8');
    final fee = TextEditingController();
    final startText = TextEditingController();
    final endText = TextEditingController();
    var start = '';
    var end = '';
    int? spaceId = _spaces.isEmpty ? null : int.tryParse('${_spaces.first['id']}');
    final body = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FormSheet(
          title: ot('Add class'),
          submitLabel: 'Add class',
          onSubmit: () {
            final body = coachingBody(
              title: title.text,
              instructor: instructor.text,
              capacity: capacity.text,
              start: start,
              end: end,
              fee: fee.text,
            );
            if (body == null) {
              ctx.toastError(ot('Add a name, an instructor, a capacity, and a start before the end.'));
              return;
            }
            Navigator.pop(ctx, {...body, 'sub_court_id': ?spaceId});
          },
          children: [
            AppTextField(controller: title, label: ot('Class name'), hint: 'e.g. Morning drills', autofocus: true),
            AppTextField(controller: instructor, label: ot('Instructor')),
            Row(
              children: [
                Expanded(
                  child: AppTextField(
                    controller: capacity,
                    label: ot('Capacity'),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppTextField(
                    controller: fee,
                    label: ot('Fee per player'),
                    hint: 'Free',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
              ],
            ),
            AppTextField(
              controller: startText,
              label: ot('Starts'),
              readOnly: true,
              suffix: const Icon(Icons.event),
              onTap: () async {
                final picked = await _pickWhen(start, end);
                if (picked != null) setSheet(() => startText.text = _whenLabel(start = picked));
              },
            ),
            AppTextField(
              controller: endText,
              label: ot('Ends'),
              readOnly: true,
              suffix: const Icon(Icons.event),
              onTap: () async {
                final picked = await _pickWhen(end, start);
                if (picked != null) setSheet(() => endText.text = _whenLabel(end = picked));
              },
            ),
            if (_spaces.isNotEmpty)
              DropdownButtonFormField<int?>(
                borderRadius: BorderRadius.circular(AppRadius.md),
                initialValue: spaceId,
                decoration: InputDecoration(labelText: ot('Court')),
                items: [
                  for (final sp in _spaces)
                    DropdownMenuItem<int?>(value: int.tryParse('${sp['id']}'), child: Text('${sp['name'] ?? 'Court'}')),
                  DropdownMenuItem<int?>(value: null, child: Text(ot('The whole venue'))),
                ],
                onChanged: (value) => setSheet(() => spaceId = value),
              ),
            Text(
              spaceId == null
                  ? 'Saving the class closes the whole venue for that time. Players pay the fee at the class.'
                  : 'Saving the class closes this court for that time. Players pay the fee at the class.',
              style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
    for (final c in [title, instructor, capacity, fee, startText, endText]) {
      c.dispose();
    }
    if (body == null) return;
    await _run(
      () => Api().post('/courts/${widget.courtId}/coaching', data: body),
      'The class could not be saved.',
    );
  }

  Future<void> _addPlayer(int sessionId) async {
    final name = TextEditingController();
    final body = await showAppSheet<Map<String, String>>(
      context: context,
      builder: (ctx) => FormSheet(
        title: ot('Add player'),
        submitLabel: 'Add',
        onSubmit: () {
          final body = enrollmentBody(name.text);
          if (body == null) {
            ctx.toastError(ot('Add the player name.'));
            return;
          }
          Navigator.pop(ctx, body);
        },
        children: [
          AppTextField(controller: name, label: ot('Player name'), autofocus: true),
        ],
      ),
    );
    name.dispose();
    if (body == null) return;
    await _run(
      () => Api().post('/coaching-sessions/$sessionId/enrollments', data: body),
      'The player could not be added.',
    );
  }

  Future<void> _cancel(int sessionId) async {
    final ok = await AppConfirmDialog.show(context,
        title: ot('Cancel this class?'), body: 'The court time opens again for bookings.', confirmLabel: 'Cancel class', cancelLabel: 'Keep');
    if (ok != true || !mounted) return;
    await _run(() => Api().post('/coaching-sessions/$sessionId/cancel'), 'The class could not be cancelled.');
  }

  Future<void> _mark(int sessionId, int enrollmentId, String mark) async {
    final body = attendanceBody(mark);
    if (body == null) return;
    await _run(
      () => Api().post('/coaching-sessions/$sessionId/enrollments/$enrollmentId/attendance', data: body),
      'Attendance could not be saved.',
    );
  }

  Future<void> _paid(int sessionId, int enrollmentId, String method) => _run(
        () => Api().post('/coaching-sessions/$sessionId/enrollments/$enrollmentId/paid', data: {'method': method}),
        'The payment could not be saved.',
      );

  /// One action at a time, then reload the list.
  Future<void> _run(Future<Object?> Function() call, String fallback) async {
    setState(() => _acting = true);
    try {
      final res = await call();
      final data = res is Response ? res.data : null;
      if (mounted && data is Map && data['message'] != null) context.toastSuccess('${data['message']}');
      await _load();
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: fallback));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  int _id(Map row) => int.tryParse('${row['id']}') ?? 0;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(ot('Coaching'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(tooltip: ot('Add class'), onPressed: _acting ? null : _addClass, icon: const Icon(AppIcons.plus))],
      ),
      body: _loading
          ? AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              color: brand.primary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                  if (_error == null && _sessions.isEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: TabEmptyMessage(
                        icon: AppIcons.users,
                        title: ot('No classes yet'),
                        subtitle: ot('Tap + to add a class with an instructor and a capacity'),
                      ),
                    ),
                  for (final session in _sessions) _sessionCard(session),
                ],
              ),
            ),
    );
  }

  Widget _sessionCard(Map<String, dynamic> session) {
    final scheduled = session['status'] == 'scheduled';
    final players = (session['enrollments'] as List? ?? const []).whereType<Map>();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${session['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 2),
          Text(coachingLine(session), style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.3)),
          if (players.isNotEmpty) const Divider(height: 20),
          for (final player in players)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${player['display_name']}${player['attendance'] == null ? '' : ' · ${player['attendance']}'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (classFeeLabel(player) != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(classFeeLabel(player)!,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: player['paid_method'] == null ? AppColors.warningDark : AppColors.secondary)),
                  ),
                if (classFeeLabel(player) != null && player['paid_method'] == null) ...[
                  TextButton(onPressed: _acting ? null : () => _paid(_id(session), _id(player), 'cash'), child: Text(ot('Cash'))),
                  TextButton(onPressed: _acting ? null : () => _paid(_id(session), _id(player), 'external_upi'), child: Text(ot('UPI'))),
                ],
                if (scheduled && player['attendance'] == null) ...[
                  TextButton(onPressed: _acting ? null : () => _mark(_id(session), _id(player), 'present'), child: Text(ot('Present'))),
                  TextButton(onPressed: _acting ? null : () => _mark(_id(session), _id(player), 'absent'), child: Text(ot('Absent'))),
                ],
              ],
            ),
          if (scheduled)
            Row(
              children: [
                TextButton.icon(
                  onPressed: _acting ? null : () => _addPlayer(_id(session)),
                  icon: const Icon(AppIcons.plus, size: 16),
                  label: Text(ot('Add player')),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _acting ? null : () => _cancel(_id(session)),
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                  child: Text(ot('Cancel class')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
