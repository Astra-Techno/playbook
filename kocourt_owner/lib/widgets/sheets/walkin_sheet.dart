import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../screens/owner/owner_copy.dart';
import '../../screens/owner/walk_in_fields.dart';
import '../form_gap.dart';
import '../phone_field.dart';

class WalkInSheet extends StatefulWidget {
  final int courtId;
  final String date;
  final String? startTime;
  final int? spaceId;
  final List<Map<String, dynamic>> spaces;

  const WalkInSheet({
    super.key,
    required this.courtId,
    required this.date,
    this.startTime,
    this.spaceId,
    this.spaces = const [],
  });

  /// Opens the add-booking sheet. Loads spaces when [spaces] is omitted.
  static Future<bool> open(
    BuildContext context, {
    required int courtId,
    String? date,
    List<Map<String, dynamic>>? spaces,
  }) async {
    var rows = spaces;
    if (rows == null) {
      try {
        final res = await Api().get('/sub-courts', params: {'court_id': courtId});
        rows = spaceRows(res.data);
      } catch (caught) {
        if (context.mounted) {
          context.toastError(Api.failureMessage(caught, fallback: ot('Could not load spaces.')));
        }
        return false;
      }
    }
    if (!context.mounted) return false;
    final saved = await show(
      context,
      courtId: courtId,
      date: date ?? bookingDay(DateTime.now()),
      spaces: rows,
    );
    return saved == true;
  }

  static Future<bool?> show(
    BuildContext context, {
    required int courtId,
    required String date,
    String? startTime,
    int? spaceId,
    List<Map<String, dynamic>> spaces = const [],
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WalkInSheet(
        courtId: courtId,
        date: date,
        startTime: startTime,
        spaceId: spaceId,
        spaces: spaces,
      ),
    );
  }

  @override
  State<WalkInSheet> createState() => _WalkInSheetState();
}

class _WalkInSheetState extends State<WalkInSheet> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  late int _hour;
  List<WalkInHour>? _hours;
  int? _spaceId;
  String _collectionMethod = 'pay_at_venue';
  bool _submitting = false;
  bool _weekly = false;
  /// What each hour costs for the chosen space and day (pricing rules
  /// included), from the same server rules that price the booking.
  Map<int, double>? _prices;
  int _weeks = 4;
  String? _error;

  @override
  void initState() {
    super.initState();
    final parsed = widget.startTime != null ? int.tryParse(widget.startTime!.split(':').first) : null;
    final hour = parsed ?? DateTime.now().hour;
    _hour = hour < 0 || hour > 23 ? 0 : hour;
    _spaceId = widget.spaceId;
    if ((_spaceId == null || _spaceId! <= 0) && widget.spaces.isNotEmpty) {
      _spaceId = int.tryParse('${widget.spaces.first['id']}');
    }
    _loadHours(keepHour: parsed != null);
  }

  /// Offers the venue's open hours only, marking hours already booked or
  /// closed for the chosen space. If this fails, every hour stays on offer
  /// and the server still refuses a clash.
  Future<void> _loadHours({bool keepHour = false}) async {
    try {
      final space = _spaceId ?? 0;
      final results = await Future.wait([
        Api().get('/courts/${widget.courtId}'),
        Api().get('/bookings', params: {
          'court_id': widget.courtId,
          'date': widget.date,
          if (space > 0) 'sub_court_id': space,
        }),
        Api().get('/blocked-slots', params: {
          'court_id': widget.courtId,
          'date': widget.date,
          if (space > 0) 'sub_court_id': space,
        }),
      ]);
      Map<int, double>? prices;
      try {
        final priced = await Api().get('/pricing-rules/calculate-day', params: {
          'court_id': widget.courtId,
          'date': widget.date,
          if (space > 0) 'sub_court_id': space,
        });
        prices = walkInPrices(priced.data);
      } catch (_) {
        // No price line; the booking is still priced by the server.
      }
      final court = results[0].data is Map ? results[0].data as Map : const {};
      final venue = court['court'] is Map ? court['court'] as Map : court;
      final busy = <(String, String)>[];
      final bookings = results[1].data is Map ? results[1].data['records'] : null;
      for (final b in bookings is List ? bookings : const []) {
        if (b is! Map || '${b['status']}' == 'cancelled') continue;
        busy.add(('${b['start_time'] ?? ''}', '${b['end_time'] ?? ''}'));
      }
      final blocks = results[2].data is Map ? results[2].data['blocks'] : null;
      for (final b in blocks is List ? blocks : const []) {
        if (b is! Map) continue;
        busy.add(('${b['applies_start'] ?? b['start_time'] ?? ''}', '${b['applies_end'] ?? b['end_time'] ?? ''}'));
      }
      final hours = walkInHours(
        date: widget.date,
        openTime: venue['open_time'],
        closeTime: venue['close_time'],
        busy: busy,
      );
      if (!mounted) return;
      setState(() {
        _hours = hours;
        _prices = prices;
        final current = hours.where((h) => h.hour == _hour && !h.taken);
        if (!(keepHour && current.isNotEmpty)) {
          _hour = defaultWalkInHour(hours, date: widget.date) ?? _hour;
        }
      });
    } catch (_) {
      // Keep the plain 24-hour list.
    }
  }

  String get _dayLabel {
    final day = DateTime.tryParse(widget.date);
    return day == null ? widget.date : otDay(day, relative: false);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final body = walkInBody(
        courtId: widget.courtId,
        date: widget.date,
        startHour: _hour,
        guestName: _nameController.text,
        guestPhone: _phoneController.text,
        spaceId: _spaceId,
        spaceRequired: widget.spaces.isNotEmpty,
        collectionMethod: _collectionMethod,
      );
      if (_weekly) {
        final res = await Api().post('/bookings/recurring', data: weeklyWalkInBody(body, weeks: _weeks));
        if (mounted) context.toastInfo('${res.data['message'] ?? ot('Weekly booking saved.')}');
      } else {
        final res = await Api().post('/bookings', data: body);
        if (mounted) context.toastSuccess('${(res.data is Map ? res.data['message'] : null) ?? ot('Booking saved.')}');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (caught) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = caught is WalkInFieldError
            ? caught.message
            : Api.failureMessage(caught, fallback: ot('Could not save this walk-in.'));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40, height: 4,
              decoration: BoxDecoration(color: AppColors.textDisabled, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 16),
          Text(ot('Add booking'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text('$_dayLabel · ${hourLabel(_hour)}', style: const TextStyle(color: AppColors.textMuted)),
          const SizedBox(height: 12),
          if (walkInStartHasPassed(widget.date, _hour))
            Text(
              ot('This hour has already passed. It will be saved as completed for billing (Recorded after play).'),
              style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.textMuted),
            ),
          const SizedBox(height: 16),
          FormGap(
            children: [
              if (widget.spaces.isNotEmpty)
                DropdownButtonFormField<int>(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  initialValue: _spaceId,
                  decoration: InputDecoration(labelText: ot('Space')),
                  items: [
                    for (final space in widget.spaces)
                      if (int.tryParse('${space['id']}') != null)
                        DropdownMenuItem(value: int.parse('${space['id']}'), child: Text('${space['name'] ?? ot('Space')}')),
                  ],
                  onChanged: (value) {
                    setState(() => _spaceId = value);
                    _loadHours(keepHour: true);
                  },
                ),
              DropdownButtonFormField<String>(
                borderRadius: BorderRadius.circular(AppRadius.md),
                initialValue: _collectionMethod,
                decoration: InputDecoration(labelText: ot('Payment')),
                items: [
                  for (final method in walkInCollectionMethods)
                    DropdownMenuItem(value: method, child: Text(ot(collectionLabel(method) ?? method))),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _collectionMethod = value);
                },
              ),
              DropdownButtonFormField<int>(
                key: ValueKey('hours-${_hours?.length}-$_spaceId-$_hour'),
                borderRadius: BorderRadius.circular(AppRadius.md),
                initialValue: _hour,
                decoration: InputDecoration(
                  labelText: ot('Hour'),
                  helperText: _hours == null ? null : ot('Open hours only. Booked or closed hours are greyed out.'),
                  helperMaxLines: 2,
                ),
                items: [
                  for (final h in _hours ?? [for (var hour = 0; hour <= 23; hour++) WalkInHour(hour)])
                    DropdownMenuItem(
                      value: h.hour,
                      enabled: !h.taken,
                      child: Text(
                        h.taken ? otf('{0} · taken', [hourLabel(h.hour)]) : hourLabel(h.hour),
                        style: h.taken ? const TextStyle(color: AppColors.textDisabled) : null,
                      ),
                    ),
                  // Keep a preset hour outside open hours selectable rather than crash.
                  if (_hours != null && !_hours!.any((h) => h.hour == _hour))
                    DropdownMenuItem(value: _hour, child: Text(hourLabel(_hour))),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _hour = value);
                },
              ),
              TextField(
                controller: _nameController,
                decoration: InputDecoration(labelText: ot('Guest name')),
                textCapitalization: TextCapitalization.words,
              ),
              PhoneField(
                controller: _phoneController,
                label: ot('Guest mobile'),
                helperText: ot('Optional · 10 digits if entered'),
              ),
              if (!walkInStartHasPassed(widget.date, _hour)) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _weekly,
                  onChanged: (value) => setState(() => _weekly = value),
                  title: Text(ot('Repeat weekly'), style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(ot('Same hour every week. Taken dates are skipped.')),
                ),
                if (_weekly)
                  DropdownButtonFormField<int>(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    initialValue: _weeks,
                    decoration: InputDecoration(labelText: ot('For how many weeks')),
                    items: [for (var w = 2; w <= 12; w++) DropdownMenuItem(value: w, child: Text('$w weeks'))],
                    onChanged: (value) {
                      if (value != null) setState(() => _weeks = value);
                    },
                  ),
              ],
              if (_prices?[_hour] != null)
                Semantics(
                  identifier: 'walkin_price',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: context.brand.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            otf('Price for {0}', [hourRangeLabel(_hour)]),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(rupees(_prices![_hour]), style: AppFonts.score(fontSize: 20, color: context.brand.primary)),
                      ],
                    ),
                  ),
                ),
              if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.error)),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const AppSpinner(color: Colors.white)
                      : Text(
                          walkInStartHasPassed(widget.date, _hour) ? ot('Save for billing') : ot('Add booking'),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                ),
              ),
            ],
          ),
        ],
        ),
      ),
    );
  }
}
