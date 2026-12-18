import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner_copy.dart';
import 'space_fields.dart';

class SpaceFormScreen extends StatefulWidget {
  final int courtId;
  final int? spaceId;
  final Map<String, dynamic>? initial;

  const SpaceFormScreen({
    super.key,
    required this.courtId,
    this.spaceId,
    this.initial,
  });

  @override
  State<SpaceFormScreen> createState() => _SpaceFormScreenState();
}

class _SpaceFormScreenState extends State<SpaceFormScreen> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _capacity;
  late final TextEditingController _rate;
  late String _mode;
  String? _sport;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _name = TextEditingController(text: '${initial?['name'] ?? ''}');
    _description = TextEditingController(text: '${initial?['description'] ?? ''}');
    _capacity = TextEditingController(text: '${initial?['capacity'] ?? 1}');
    final rate = initial?['hourly_rate'];
    _rate = TextEditingController(text: rate == null || '$rate'.isEmpty ? '' : '$rate');
    final mode = '${initial?['booking_mode'] ?? 'exclusive'}';
    _mode = spaceBookingModes.contains(mode) ? mode : 'exclusive';
    final sport = '${initial?['sport'] ?? ''}';
    _sport = sport.isEmpty ? null : sport;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _capacity.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    Map<String, dynamic> body;
    try {
      body = spaceWriteBody(
        courtId: widget.spaceId == null ? widget.courtId : null,
        name: _name.text,
        description: _description.text,
        capacityText: _capacity.text,
        hourlyRateText: _rate.text,
        bookingMode: _mode,
        sport: _sport,
      );
    } on SpaceFieldError catch (error) {
      setState(() => _error = error.message);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.spaceId == null) {
        await Api().post('/sub-courts', data: body);
      } else {
        await Api().put('/sub-courts/${widget.spaceId}', data: body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = Api.failureMessage(error, fallback: ot('Could not save this space.'));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.spaceId != null;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(editing ? ot('Edit space') : ot('Add space'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: ot('Name'), hintText: ot('Court 1, Lane A, Pool')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: InputDecoration(labelText: ot('Description')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            decoration: InputDecoration(labelText: ot('Hourly rate'), hintText: ot('Leave blank to use the venue rate')),
          ),
          const SizedBox(height: 20),
          Text(ot('Sport'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(ot('Set this when the venue has more than one sport, so players find this space.'),
              style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text(ot('Same as venue')),
                selected: _sport == null,
                onSelected: _saving ? null : (_) => setState(() => _sport = null),
              ),
              for (final c in sportCategories.where((c) => c.id != 'All'))
                ChoiceChip(
                  avatar: SportIcon(c.id, size: 18, fallback: c.icon),
                  label: Text(ot(c.label)),
                  selected: _sport == c.id,
                  onSelected: _saving ? null : (_) => setState(() => _sport = c.id),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(ot('Booking mode'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'exclusive', label: Text(ot('Exclusive'))),
              ButtonSegment(value: 'shared', label: Text(ot('Shared'))),
            ],
            selected: {_mode},
            onSelectionChanged: _saving ? null : (value) => setState(() => _mode = value.first),
          ),
          const SizedBox(height: 8),
          Text(
            _mode == 'shared'
                ? ot('Overlapping bookings are allowed until capacity is reached. Each booking uses one place.')
                : ot('One confirmed booking at a time. Capacity is stored but not used for exclusive spaces.'),
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _capacity,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: ot('Capacity')),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? ot('Saving…') : (editing ? ot('Save space') : ot('Add space'))),
          ),
        ],
      ),
    );
  }
}
