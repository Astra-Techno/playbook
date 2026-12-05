import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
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
          context.toastError(Api.failureMessage(caught, fallback: 'Could not load spaces.'));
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
  int? _spaceId;
  String _collectionMethod = 'pay_at_venue';
  bool _submitting = false;
  bool _weekly = false;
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
        if (mounted) context.toastInfo('${res.data['message'] ?? 'Weekly booking saved.'}');
      } else {
        final res = await Api().post('/bookings', data: body);
        if (mounted) context.toastSuccess('${(res.data is Map ? res.data['message'] : null) ?? 'Booking saved.'}');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (caught) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = caught is WalkInFieldError
            ? caught.message
            : Api.failureMessage(caught, fallback: 'Could not save this walk-in.');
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
          const Text('Add booking', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text('${widget.date} · $_hour:00', style: const TextStyle(color: AppColors.textMuted)),
          const SizedBox(height: 12),
          Text(
            walkInStartHasPassed(widget.date, _hour)
                ? 'This hour has already passed. It will be saved as completed for billing (Recorded after play).'
                : 'This confirms the hour for the guest. The price is calculated on the server and stored with the method below.',
            style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.textMuted),
          ),
          const SizedBox(height: 16),
          FormGap(
            children: [
              if (widget.spaces.isNotEmpty)
                DropdownButtonFormField<int>(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  initialValue: _spaceId,
                  decoration: const InputDecoration(labelText: 'Space'),
                  items: [
                    for (final space in widget.spaces)
                      if (int.tryParse('${space['id']}') != null)
                        DropdownMenuItem(value: int.parse('${space['id']}'), child: Text('${space['name'] ?? 'Space'}')),
                  ],
                  onChanged: (value) => setState(() => _spaceId = value),
                ),
              DropdownButtonFormField<String>(
                borderRadius: BorderRadius.circular(AppRadius.md),
                initialValue: _collectionMethod,
                decoration: const InputDecoration(labelText: 'How the price is taken'),
                items: [
                  for (final method in walkInCollectionMethods)
                    DropdownMenuItem(value: method, child: Text(collectionLabel(method) ?? method)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _collectionMethod = value);
                },
              ),
              DropdownButtonFormField<int>(
                borderRadius: BorderRadius.circular(AppRadius.md),
                initialValue: _hour,
                decoration: const InputDecoration(labelText: 'Hour'),
                items: [for (var hour = 0; hour <= 23; hour++) DropdownMenuItem(value: hour, child: Text('${hour.toString().padLeft(2, '0')}:00'))],
                onChanged: (value) {
                  if (value != null) setState(() => _hour = value);
                },
              ),
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: 'Guest name'),
                textCapitalization: TextCapitalization.words,
              ),
              PhoneField(
                controller: _phoneController,
                label: 'Guest mobile',
                helperText: 'Optional · 10 digits if entered',
              ),
              if (!walkInStartHasPassed(widget.date, _hour)) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _weekly,
                  onChanged: (value) => setState(() => _weekly = value),
                  title: const Text('Repeat weekly', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Same hour every week. Taken dates are skipped.'),
                ),
                if (_weekly)
                  DropdownButtonFormField<int>(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    initialValue: _weeks,
                    decoration: const InputDecoration(labelText: 'For how many weeks'),
                    items: [for (var w = 2; w <= 12; w++) DropdownMenuItem(value: w, child: Text('$w weeks'))],
                    onChanged: (value) {
                      if (value != null) setState(() => _weeks = value);
                    },
                  ),
              ],
              if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.error)),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const AppSpinner(color: Colors.white)
                      : Text(
                          walkInStartHasPassed(widget.date, _hour) ? 'Save for billing' : 'Add booking',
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
