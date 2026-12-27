import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

class CreateMatchSheet extends StatefulWidget {
  final VoidCallback onCreated;
  const CreateMatchSheet({super.key, required this.onCreated});

  @override
  State<CreateMatchSheet> createState() => _CreateMatchSheetState();
}

class _CreateMatchSheetState extends State<CreateMatchSheet> {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  int _playersNeeded = 2;
  String? _selectedSport;
  Map<String, dynamic>? _selectedCourt;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _startTime = const TimeOfDay(hour: 18, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 19, minute: 0);
  bool _submitting = false;
  List<Map<String, dynamic>> _courts = [];
  bool _loadingCourts = true;

  @override
  void initState() {
    super.initState();
    _loadCourts();
  }

  Future<void> _loadCourts() async {
    try {
      final venues = context.read<VenueProvider>();
      final params = <String, dynamic>{};
      if (venues.userLat != null && venues.userLng != null) {
        params['lat'] = venues.userLat;
        params['lng'] = venues.userLng;
        params['radius'] = 50;
      }
      final res = await Api().get('/courts', params: params);
      _courts = List<Map<String, dynamic>>.from(
        (res.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: tr('Venues could not be loaded. Close and try again.')));
    }
    if (mounted) setState(() => _loadingCourts = false);
  }

  /// Venues for the chosen sport (all of them until a sport is picked).
  List<Map<String, dynamic>> get _venuesForSport {
    final sport = _selectedSport;
    if (sport == null) return _courts;
    return _courts.where((c) => '${c['type']}' == sport).toList();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _pickTime(bool isStart) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startTime = picked;
          if (_endTime.hour <= picked.hour) {
            _endTime = TimeOfDay(hour: (picked.hour + 1).clamp(0, 23), minute: picked.minute);
          }
        } else {
          _endTime = picked;
        }
      });
    }
  }

  Future<void> _submit() async {
    if (_selectedCourt == null) {
      context.read<ToastProvider>().error(tr('Select a venue'));
      return;
    }
    final problem = gameTimeProblem(_selectedDate, _startTime, _endTime, DateTime.now());
    if (problem != null) {
      context.read<ToastProvider>().error(problem);
      return;
    }
    setState(() => _submitting = true);
    try {
      final date = '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';
      final start = '${_startTime.hour.toString().padLeft(2, '0')}:${_startTime.minute.toString().padLeft(2, '0')}:00';
      final end = '${_endTime.hour.toString().padLeft(2, '0')}:${_endTime.minute.toString().padLeft(2, '0')}:00';

      await Api().post('/match-requests', data: {
        'court_id': _selectedCourt!['id'],
        'title': _titleController.text.trim().isEmpty ? tr('Looking for players') : _titleController.text.trim(),
        'sport': _selectedSport ?? _selectedCourt!['type'],
        'date': date,
        'start_time': start,
        'end_time': end,
        'players_needed': _playersNeeded,
        'notes': _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
      });
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      final router = GoRouter.of(context);
      final courtId = _selectedCourt!['id'];
      // Posting a game finds players; the court is booked separately. Offer
      // that next step straight away, with the same day and start hour.
      final book = await AppConfirmDialog.show(
        context,
        title: tr('Game posted'),
        body: tr('Players can now find it. Book the court too, so the time is held for your game.'),
        cancelLabel: tr('Later'),
        confirmLabel: tr('Book the court'),
        icon: Icons.event_available_rounded,
      );
      if (!mounted) return;
      Navigator.pop(context);
      widget.onCreated();
      if (book == true) router.push(Uri(path: '/courts/$courtId', queryParameters: {'date': date, 'hour': '${_startTime.hour}'}).toString());
    } catch (e) {
      if (mounted) context.read<ToastProvider>().error(Api.failureMessage(e, fallback: tr('Failed to create match')));
    }
    if (mounted) setState(() => _submitting = false);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(color: AppColors.textDisabled, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 20),
            Text(tr('Create a game'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(tr('Find players for your game'), style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
            const SizedBox(height: 24),

            // Venue selection
            Text(tr('Venue'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            _loadingCourts
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: AppSpinner()),
                  )
                : Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.playerBorder)),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        value: _selectedCourt == null ? null : '${_selectedCourt!['id']}',
                        hint: Text(tr('Select venue')),
                        isExpanded: true,
                        items: _venuesForSport.map((c) => DropdownMenuItem<String>(
                          value: '${c['id']}',
                          child: Text(c['name'] ?? '', overflow: TextOverflow.ellipsis),
                        )).toList(),
                        onChanged: (id) {
                          setState(() {
                            _selectedCourt = _courts.firstWhere((c) => '${c['id']}' == id);
                            final type = '${_selectedCourt?['type'] ?? ''}';
                            if (type.isNotEmpty) _selectedSport = type;
                          });
                        },
                      ),
                    ),
                  ),
            if (!_loadingCourts && _selectedSport != null && _venuesForSport.isEmpty) ...[
              const SizedBox(height: 6),
              Text(tr('No venue nearby offers this sport yet.'), style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
            ],
            const SizedBox(height: 6),
            Text(
              tr('Posting a game finds players. You can book the court right after.'),
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 16),

            // Title
            Text(tr('Title (optional)'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            TextField(
              controller: _titleController,
              decoration: InputDecoration(
                hintText: tr('Looking for players'),
              ),
            ),
            const SizedBox(height: 16),

            // Sport
            Text(tr('Sport'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: EdgeFade(
                child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 24),
                children: sportCategories.where((s) => s.id != 'All').map((sport) {
                  final selected = _selectedSport == sport.id;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => setState(() {
                        _selectedSport = sport.id;
                        // A venue that doesn't offer this sport can't host the game.
                        if (_selectedCourt != null && '${_selectedCourt!['type']}' != sport.id) _selectedCourt = null;
                      }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: selected ? AppColors.playerPrimary : AppColors.surfaceDim,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        alignment: Alignment.center,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          SportIcon(sport.id, size: 18, tone: selected ? Colors.white : null, tint: selected ? AppColors.playerPrimary : null, fallback: sport.icon),
                          const SizedBox(width: 6),
                          Text(
                            tr(sport.label),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: selected ? Colors.white : AppColors.textSecondary,
                            ),
                          ),
                        ]),
                      ),
                    ),
                  );
                }).toList(),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Date & Time
            Text(tr('Date and time'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            Column(
              children: [
                GestureDetector(
                  onTap: _pickDate,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.playerBorder)),
                    child: Row(
                      children: [
                        Icon(AppIcons.calendarDays, size: 16, color: AppColors.textSecondary),
                        const SizedBox(width: 8),
                        Text(
                          DateFormat('d MMM yyyy').format(_selectedDate),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _pickTime(true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.playerBorder)),
                          alignment: Alignment.center,
                          child: Text(_startTime.format(context), style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text('–', style: TextStyle(color: AppColors.textMuted)),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _pickTime(false),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.playerBorder)),
                          alignment: Alignment.center,
                          child: Text(_endTime.format(context), style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Players needed
            Text(tr('Players needed'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            Row(
              children: [
                GestureDetector(
                  onTap: () {
                    if (_playersNeeded > 1) setState(() => _playersNeeded--);
                  },
                  child: Container(
                    width: 40, height: 40,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.playerBorder)),
                    child: const Icon(AppIcons.minus, size: 18),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text('$_playersNeeded', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ),
                GestureDetector(
                  onTap: () {
                    if (_playersNeeded < 30) setState(() => _playersNeeded++);
                  },
                  child: Container(
                    width: 40, height: 40,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: AppColors.playerBorder)),
                    child: const Icon(AppIcons.plus, size: 18),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Notes
            Text(tr('Notes (optional)'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 8),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: tr('Skill level, rules, etc.'),
              ),
            ),
            const SizedBox(height: 24),

            // Submit
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const AppSpinner(color: Colors.white)
                    : Text(tr('Create game'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why a new game's time cannot be posted, or null when it can.
String? gameTimeProblem(DateTime day, TimeOfDay start, TimeOfDay end, DateTime now) {
  final begins = DateTime(day.year, day.month, day.day, start.hour, start.minute);
  if (!begins.isAfter(now)) return tr('Pick a start time that has not passed yet.');
  if (end.hour * 60 + end.minute <= start.hour * 60 + start.minute) return tr('The game must end after it starts.');
  return null;
}
