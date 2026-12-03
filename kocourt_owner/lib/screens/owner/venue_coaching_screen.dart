import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../widgets/tab_status.dart';
import 'coaching_fields.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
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
    final body = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FormGap(
          children: [
            Text('Add class', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink)),
            AppTextField(controller: title, label: 'Class name', hint: 'e.g. Morning drills', autofocus: true),
            AppTextField(controller: instructor, label: 'Instructor'),
            Row(
              children: [
                Expanded(
                  child: AppTextField(
                    controller: capacity,
                    label: 'Capacity',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppTextField(
                    controller: fee,
                    label: 'Fee per player',
                    hint: 'Free',
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
              ],
            ),
            AppTextField(
              controller: startText,
              label: 'Starts',
              readOnly: true,
              suffix: const Icon(Icons.event),
              onTap: () async {
                final picked = await _pickWhen(start, end);
                if (picked != null) setSheet(() => startText.text = _whenLabel(start = picked));
              },
            ),
            AppTextField(
              controller: endText,
              label: 'Ends',
              readOnly: true,
              suffix: const Icon(Icons.event),
              helperText: 'Saving a class closes that court time. A fee is paid at the class.',
              onTap: () async {
                final picked = await _pickWhen(end, start);
                if (picked != null) setSheet(() => endText.text = _whenLabel(end = picked));
              },
            ),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      final body = coachingBody(
                        title: title.text,
                        instructor: instructor.text,
                        capacity: capacity.text,
                        start: start,
                        end: end,
                        fee: fee.text,
                      );
                      if (body == null) {
                        ctx.toastError('Add a name, an instructor, a capacity, and a start before the end.');
                        return;
                      }
                      Navigator.pop(ctx, body);
                    },
                    child: const Text('Add class'),
                  ),
                ),
              ],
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
      builder: (ctx) => FormGap(
        children: [
          Text('Add player', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ctx.brand.ink)),
          AppTextField(controller: name, label: 'Player name', autofocus: true),
          Row(
            children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel'))),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    final body = enrollmentBody(name.text);
                    if (body == null) {
                      ctx.toastError('Add the player name.');
                      return;
                    }
                    Navigator.pop(ctx, body);
                  },
                  child: const Text('Add'),
                ),
              ),
            ],
          ),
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
        title: 'Cancel this class?', body: 'The court time opens again for bookings.', confirmLabel: 'Cancel class', cancelLabel: 'Keep');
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
      await call();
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
        title: const Text('Coaching', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(tooltip: 'Add class', onPressed: _acting ? null : _addClass, icon: const Icon(AppIcons.plus))],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: brand.primary))
          : RefreshIndicator(
              onRefresh: _load,
              color: brand.primary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                  if (_error == null && _sessions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: TabEmptyMessage(
                        icon: AppIcons.users,
                        title: 'No classes yet',
                        subtitle: 'Tap + to add a class with an instructor and a capacity',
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
                  TextButton(onPressed: _acting ? null : () => _paid(_id(session), _id(player), 'cash'), child: const Text('Cash')),
                  TextButton(onPressed: _acting ? null : () => _paid(_id(session), _id(player), 'external_upi'), child: const Text('UPI')),
                ],
                if (scheduled && player['attendance'] == null) ...[
                  TextButton(onPressed: _acting ? null : () => _mark(_id(session), _id(player), 'present'), child: const Text('Present')),
                  TextButton(onPressed: _acting ? null : () => _mark(_id(session), _id(player), 'absent'), child: const Text('Absent')),
                ],
              ],
            ),
          if (scheduled)
            Row(
              children: [
                TextButton.icon(
                  onPressed: _acting ? null : () => _addPlayer(_id(session)),
                  icon: const Icon(AppIcons.plus, size: 16),
                  label: const Text('Add player'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _acting ? null : () => _cancel(_id(session)),
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                  child: const Text('Cancel class'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
