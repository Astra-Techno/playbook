import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../widgets/tab_phase.dart';
import '../../widgets/tab_status.dart';
import 'schedule_fields.dart';
import 'owner_copy.dart';

class BlockSlotsScreen extends StatefulWidget {
  final int courtId;
  final int? spaceId;
  const BlockSlotsScreen({super.key, required this.courtId, this.spaceId});

  @override
  State<BlockSlotsScreen> createState() => _BlockSlotsScreenState();
}

class _BlockSlotsScreenState extends State<BlockSlotsScreen> {
  List<Map<String, dynamic>> _blocked = [];
  List<Map<String, dynamic>> _spaces = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.spaceId == null) _loadSpaces();
  }

  /// Opened from the venue: offer each space too, so one court can be closed alone.
  Future<void> _loadSpaces() async {
    try {
      final res = await Api().get('/sub-courts', params: {'court_id': widget.courtId});
      final rows = res.data is Map ? (res.data['sub_courts'] ?? res.data['records']) : res.data;
      if (rows is List && mounted) {
        setState(() => _spaces = rows.whereType<Map>().map((r) => Map<String, dynamic>.from(r)).toList());
      }
    } catch (_) {
      // Without the list the closure covers the whole venue, as before.
    }
  }

  Future<void> _load() async {
    String? error;
    List<Map<String, dynamic>>? blocks;
    try {
      final res = await Api().get('/blocked-slots', params: {
        'court_id': widget.courtId,
        if (widget.spaceId != null) 'sub_court_id': widget.spaceId,
      });
      final raw = res.data['blocks'];
      if (raw is! List) throw FormatException('Missing blocks');
      blocks = raw.map((row) => Map<String, dynamic>.from(row as Map)).toList();
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load closures.'));
    }
    if (!mounted) return;
    setState(() {
      if (blocks != null) _blocked = blocks;
      _error = error;
      _loading = false;
    });
  }

  Future<void> _addBlock() async {
    var start = DateTime.now().add(const Duration(hours: 1));
    var end = start.add(const Duration(hours: 2));
    final reasonCtrl = TextEditingController();
    var kind = 'maintenance';
    var repeat = false;
    int? spaceId = widget.spaceId;

    final saved = await showAppSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => FormSheet(
          title: ot('Close a time'),
          submitLabel: ot('Close'),
          onSubmit: () async {
                try {
                  final body = blockRangeBody(
                    courtId: widget.courtId,
                    spaceId: spaceId,
                    start: start,
                    end: end,
                    reason: reasonCtrl.text,
                    blockKind: kind,
                    repeatAnnually: repeat,
                  );
                  try {
                    await Api().post('/blocked-slots', data: body);
                  } on DioException catch (e) {
                    final data = e.response?.data;
                    if (e.response?.statusCode != 409 || data is! Map || data['bookings'] is! List) rethrow;
                    final affected = (data['bookings'] as List).whereType<Map>().map((r) => Map<String, dynamic>.from(r)).toList();
                    if (!ctx.mounted) return;
                    final choice = await _askAboutBookings(ctx, affected);
                    if (choice == null) return;
                    if (choice == _BookingChoice.cancel) {
                      for (final b in affected) {
                        await Api().delete('/bookings/${b['id']}');
                      }
                    }
                    await Api().post('/blocked-slots', data: {...body, 'bookings_ack': true});
                    if (ctx.mounted && choice == _BookingChoice.cancel) {
                      ctx.toastSuccess(affected.length == 1
                          ? ot('Closed. The booking was cancelled with a full refund and the player was told.')
                          : otf('Closed. {0} bookings were cancelled with a full refund and the players were told.', [affected.length]));
                    }
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (caught) {
                  if (!ctx.mounted) return;
                  final message = caught is ScheduleFieldError
                      ? caught.message
                      : Api.failureMessage(caught, fallback: ot('Could not close this time.'));
                  ctx.toastError(message);
                }
              },
          children: [
                if (widget.spaceId == null && _spaces.isNotEmpty) ...[
                  DropdownButtonFormField<int?>(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    initialValue: spaceId,
                    decoration: InputDecoration(labelText: ot('Close')),
                    items: [
                      DropdownMenuItem<int?>(value: null, child: Text(ot('The whole venue'))),
                      for (final s in _spaces)
                        DropdownMenuItem<int?>(value: int.tryParse('${s['id']}'), child: Text('${s['name'] ?? ot('Space')}')),
                    ],
                    onChanged: (value) => setDialogState(() => spaceId = value),
                  ),
                ],
                Text(
                  spaceId == null
                      ? ot('This closes every space. If bookings fall inside, you choose what happens to them next.')
                      : ot('This closes this space. A whole-venue closure still applies here. If bookings fall inside, you choose what happens to them next.'),
                  style: const TextStyle(fontSize: 12, height: 1.4),
                ),
                _whenTile(ctx, ot('Starts'), start, (value) => setDialogState(() => start = value)),
                _whenTile(ctx, ot('Ends'), end, (value) => setDialogState(() => end = value)),
                TextField(controller: reasonCtrl, decoration: InputDecoration(labelText: ot('Reason (optional)'))),
                DropdownButtonFormField<String>(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  initialValue: kind,
                  items: [
                    for (final item in blockKinds)
                      DropdownMenuItem(value: item, child: Text(blockKindLabel(item))),
                  ],
                  onChanged: (value) => setDialogState(() => kind = value ?? 'other'),
                  decoration: InputDecoration(labelText: ot('Kind')),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(ot('Repeat every year')),
                  value: repeat,
                  onChanged: (value) => setDialogState(() => repeat = value),
                ),
          ],
        ),
      ),
    );
    if (saved == true) _load();
  }

  /// Bookings inside the closure: cancel them (full refund, players told), keep them, or go back.
  Future<_BookingChoice?> _askAboutBookings(BuildContext ctx, List<Map<String, dynamic>> bookings) {
    String line(Map<String, dynamic> b) {
      final start = DateTime.tryParse('${b['start_time'] ?? ''}');
      final end = DateTime.tryParse('${b['end_time'] ?? ''}');
      final when = start != null && end != null ? '${friendlyDay(start)} · ${clockRange(start, end)}' : '${b['start_time']}';
      final space = '${b['space_name'] ?? ''}'.trim();
      return '${b['player'] ?? ot('Player')} · $when${space.isEmpty ? '' : ' · $space'}';
    }

    final n = bookings.length;
    return showDialog<_BookingChoice>(
      context: ctx,
      builder: (dCtx) => AlertDialog(
        title: Text(n == 1 ? '1 booking is inside this time' : '$n bookings are inside this time'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final b in bookings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(line(b), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              const SizedBox(height: 8),
              Text(
                ot('Cancel them to give the players a full refund and a notification. If you keep them, they still have a valid pass, so make sure they can play.'),
                style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        actionsOverflowDirection: VerticalDirection.down,
        actionsOverflowButtonSpacing: 4,
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(dCtx, _BookingChoice.cancel),
            child: Text(n == 1 ? ot('Cancel it and close') : otf('Cancel {0} and close', [n])),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dCtx, _BookingChoice.keep),
            child: Text(ot('Close, keep bookings')),
          ),
          TextButton(onPressed: () => Navigator.pop(dCtx), child: Text(ot('Back'))),
        ],
      ),
    );
  }

  Widget _whenTile(BuildContext ctx, String label, DateTime value, ValueChanged<DateTime> onChanged) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: Text(DateFormat('d MMM yyyy, h:mm a').format(value)),
      onTap: () async {
        final date = await showDatePicker(
          context: ctx,
          firstDate: DateTime.now().subtract(const Duration(days: 1)),
          lastDate: DateTime.now().add(const Duration(days: 365)),
          initialDate: value,
        );
        if (date == null || !ctx.mounted) return;
        final time = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(value));
        if (time == null) return;
        onChanged(DateTime(date.year, date.month, date.day, time.hour, time.minute));
      },
    );
  }

  /// Reopened at once, with Undo for five seconds; the server is told when the bar goes.
  Future<void> _removeBlock(int id) async {
    final at = _blocked.indexWhere((b) => b['id'] == id);
    if (at < 0) return;
    final block = _blocked[at];
    await undoable(
      context,
      message: ot('Time reopened for bookings'),
      undoLabel: ot('Undo'),
      failed: ot('Could not remove this closure.'),
      hide: () => setState(() => _blocked.removeAt(at)),
      restore: () {
        if (mounted) setState(() => _blocked.insert(at.clamp(0, _blocked.length), block));
      },
      commit: () async {
        await Api().delete('/blocked-slots/$id');
        if (mounted) _load();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final phase = tabPhase(loading: _loading, failed: _error != null, hasData: _blocked.isNotEmpty);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(ot('Closures'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(onPressed: _addBlock, tooltip: ot('Close a time'), icon: const Icon(AppIcons.plus))],
      ),
      body: phase == TabPhase.loading
          ? const AppLoader()
          : phase == TabPhase.failed
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: TabErrorBanner(message: _error!, onRetry: _load)))
              : RefreshIndicator(
                  onRefresh: _load,
                  color: AppColors.primary,
                  child: phase == TabPhase.empty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(20),
                          children: [
                            TabEmptyMessage(
                              icon: Icons.block,
                              title: ot('No closures'),
                              subtitle: ot('Closed times are hidden from new bookings.'),
                            ),
                          ],
                        )
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(20),
                          itemCount: _blocked.length + (_error != null ? 1 : 0),
                          itemBuilder: (_, index) {
                            if (_error != null && index == 0) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: TabErrorBanner(message: _error!, onRetry: _load),
                              );
                            }
                            final block = _blocked[index - (_error != null ? 1 : 0)];
                            return _tile(block);
                          },
                        ),
                ),
    );
  }

  Widget _tile(Map<String, dynamic> block) {
    final id = asScheduleId(block['id']);
    final scope = block['sub_court_id'] == null ? ot('Whole venue') : ot('This space');
    final repeat = block['repeat_annually'] == 1 || block['repeat_annually'] == '1';
    final kind = blockKindLabel('${block['block_kind'] ?? 'other'}');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceDim,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          StatusTag(ot('Closed'), tone: TagTone.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_blockRange(block), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                Text(
                  '$scope · $kind${repeat ? ' · every year' : ''}',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                if ('${block['reason'] ?? ''}'.trim().isNotEmpty &&
                    '${block['reason']}'.trim().toLowerCase() != kind.toLowerCase())
                  Text('${block['reason']}', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
          if (id != null)
            IconButton(
              onPressed: () => _removeBlock(id),
              tooltip: ot('Reopen'),
              icon: Icon(Icons.close, size: 18, color: AppColors.textMuted),
            ),
        ],
      ),
    );
  }

  /// "Tue 25 Nov · 2:00 PM – 4:00 PM" (falls back to the raw values).
  String _blockRange(Map<String, dynamic> block) {
    final start = DateTime.tryParse('${block['start_time'] ?? ''}');
    final end = DateTime.tryParse('${block['end_time'] ?? ''}');
    if (start == null || end == null) return '${block['start_time']} → ${block['end_time']}';
    final sameDay = start.year == end.year && start.month == end.month && start.day == end.day;
    return sameDay
        ? '${friendlyDay(start)} · ${clockRange(start, end)}'
        : '${friendlyDay(start)}, ${clock(start)} – ${friendlyDay(end)}, ${clock(end)}';
  }
}

enum _BookingChoice { cancel, keep }
