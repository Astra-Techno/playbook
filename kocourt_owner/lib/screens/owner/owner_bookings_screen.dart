import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner_copy.dart';
import '../../widgets/tab_phase.dart';
import '../../widgets/tab_status.dart';
import 'booking_detail_screen.dart';
import 'walk_in_fields.dart';
import 'attendance_fields.dart' show bookingAllows;
import '../../widgets/sheets/walkin_sheet.dart';

class OwnerBookingsScreen extends StatefulWidget {
  final bool active;
  const OwnerBookingsScreen({super.key, this.active = true});

  @override
  State<OwnerBookingsScreen> createState() => _OwnerBookingsScreenState();
}

class _OwnerBookingsScreenState extends State<OwnerBookingsScreen> {
  List<Map<String, dynamic>> _bookings = [];
  bool _loading = true;
  String? _error;
  int? _marking;

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(OwnerBookingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final ownerId = auth.userId;
    if (ownerId == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = ot('Please sign in again.');
        });
      }
      return;
    }
    if (_bookings.isEmpty && mounted) {
      setState(() => _loading = true);
    }
    String? error;
    List<Map<String, dynamic>>? bookings;
    try {
      List<Map<String, dynamic>> rows(dynamic data) => List<Map<String, dynamic>>.from(
            ((data is Map ? data['records'] : null) ?? []).map((e) => Map<String, dynamic>.from(e)),
          );
      // Staff accounts own no venue: without the staff list their Bookings tab was always empty.
      final results = await Future.wait([
        Api().get('/bookings', params: {'owner_id': ownerId}),
        Api().get('/bookings', params: {'staff_id': ownerId}),
      ]);
      bookings = ownerBookingOrder(mergeBookingRows(rows(results[0].data), rows(results[1].data)));
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load bookings.'));
    }
    if (!mounted) return;
    setState(() {
      if (bookings != null) _bookings = bookings;
      _error = error;
      _loading = false;
    });
  }

  Future<void> _addBooking() async {
    final auth = context.read<AuthProvider>();
    final ownerId = auth.userId;
    if (ownerId == null) {
      if (!mounted) return;
      context.toastInfo(ot('Please sign in again.'));
      return;
    }
    try {
      final res = await Api().get('/courts', params: {'owner_id': ownerId});
      final courts = List<Map<String, dynamic>>.from(
        (res.data['records'] ?? []).map((row) => Map<String, dynamic>.from(row as Map)),
      );
      // Managers record walk-ins at venues they staff; viewers cannot.
      final staffed = await Api().get('/court-staff/my-courts');
      final ownedIds = {for (final c in courts) '${c['id']}'};
      for (final raw in (staffed.data is Map ? staffed.data['courts'] : null) ?? const []) {
        if (raw is Map && raw['role'] == 'manager' && !ownedIds.contains('${raw['id']}')) {
          courts.add(Map<String, dynamic>.from(raw));
        }
      }
      if (!mounted) return;
      if (courts.isEmpty) {
        context.toastInfo(ot('Add a venue before recording a booking.'));
        return;
      }
      final court = courts.length == 1 ? courts.first : await _pickVenue(courts);
      final courtId = int.tryParse('${court?['id']}');
      if (court == null || courtId == null || courtId <= 0 || !mounted) return;
      final saved = await WalkInSheet.open(context, courtId: courtId, date: bookingDay(DateTime.now()));
      if (saved && mounted) _load();
    } catch (caught) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(caught, fallback: ot('Could not load your venues.')));
    }
  }

  Future<Map<String, dynamic>?> _pickVenue(List<Map<String, dynamic>> courts) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(ot('Choose a venue'), style: TextStyle(fontWeight: FontWeight.w800))),
            for (final court in courts)
              ListTile(
                title: Text('${court['name'] ?? 'Venue'}'),
                onTap: () => Navigator.pop(context, court),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        title: Text(ot('Bookings')),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addBooking,
        icon: const Icon(Icons.add),
        label: Text(ot('Add booking')),
      ),
      body: _bookingsBody(),
    );
  }

  Widget _bookingsBody() {
    final phase = tabPhase(
      loading: _loading,
      failed: _error != null,
      hasData: _bookings.isNotEmpty,
    );
    if (phase == TabPhase.loading) {
      return const AppLoader();
    }

    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
        children: [
          if (_error != null) ...[
            TabErrorBanner(message: _error!, onRetry: _load),
            const SizedBox(height: 16),
          ],
          if (phase == TabPhase.empty)
            Padding(
              padding: EdgeInsets.only(top: 100),
              child: TabEmptyMessage(
                icon: AppIcons.calendarDays,
                title: ot('No bookings yet'),
                subtitle: ot('Use Add booking to record a guest'),
              ),
            )
          else
            ..._bookings.map(_bookingTile),
        ],
      ),
    );
  }

  /// "Came" or "No-show" for a booking that ended unmarked, straight from the list.
  Future<void> _markFromList(Map<String, dynamic> b, String action) async {
    final id = int.tryParse('${b['id']}');
    if (id == null || _marking != null) return;
    setState(() => _marking = id);
    try {
      await Api().post('/bookings/$id/attendance', data: {'action': action});
      if (!mounted) return;
      setState(() => b['attendance'] = action == 'no_show' ? 'no_show' : 'checked_in');
      context.toastSuccess(action == 'no_show' ? ot('Marked as a no-show.') : ot('Marked as came.'));
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: ot('Could not mark this booking.')));
    }
    if (mounted) setState(() => _marking = null);
  }

  Widget _bookingTile(Map<String, dynamic> b) {
    final status = ownerBookingStatus(b);
    final askMark = status == 'not_marked' && '${b['type'] ?? 'hourly'}' == 'hourly' &&
        lateMarkOpen(b, DateTime.now()) && bookingAllows(b, 'attendance');
    final busy = _marking != null && '$_marking' == '${b['id']}';
    final start = DateTime.tryParse('${b['start_time'] ?? ''}');
    final end = DateTime.tryParse('${b['end_time'] ?? ''}');
    final person = '${b['guest_name'] ?? b['user_name'] ?? ''}'.isNotEmpty ? bookingPerson(b) : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: () {
            final id = int.tryParse('${b['id']}');
            if (id == null) return;
            Navigator.push<bool>(
              context,
              MaterialPageRoute(builder: (_) => BookingDetailScreen(bookingId: id)),
            ).then((changed) {
              if (changed == true) _load();
            });
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
            Row(
              children: [
                TimePlate(
                  top: start == null ? '\u2014' : clock(start),
                  bottom: start == null ? '' : otDay(start),
                  filled: false,
                  // v5: the plate wears the venue's sport colour.
                  tint: status == 'cancelled' ? null : sportTint(b['court_type']),
                  width: 76,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${b['court_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (person.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(person, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                      if (start != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (end != null) clockRange(start, end),
                            if (rupees(b['total_price']).isNotEmpty) rupees(b['total_price']),
                          ].join(' · '),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StatusTag.forBooking(status, label: ot(StatusTag.bookingStatusText(status))),
                    if (b['attendance'] == 'checked_in' && status != 'cancelled' && status != 'completed') ...[
                      const SizedBox(height: 6),
                      StatusTag(ot('Checked in'), tone: TagTone.brand),
                    ],
                  ],
                ),
              ],
            ),
            if (askMark) ...[
              const SizedBox(height: 10),
              Row(
                key: ValueKey('ask_mark_${b['id']}'),
                children: [
                  Expanded(
                    child: Text(ot('Did they come?'),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                  ),
                  OutlinedButton(
                    key: ValueKey('mark_no_show_${b['id']}'),
                    onPressed: busy ? null : () => _markFromList(b, 'no_show'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                    child: Text(ot('No-show'), style: TextStyle(color: AppColors.error)),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: ValueKey('mark_came_${b['id']}'),
                    onPressed: busy ? null : () => _markFromList(b, 'came'),
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 14)),
                    child: Text(ot('Came')),
                  ),
                ],
              ),
            ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
