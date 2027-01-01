import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../widgets/tab_phase.dart';
import '../../widgets/tab_status.dart';
import 'event_fields.dart';
import 'owner_copy.dart';

class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key});

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _events = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    var events = _events;
    try {
      final res = await Api().get('/tournaments');
      events = eventRows(res.data);
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load events.'));
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (error == null) _events = events;
      _loading = false;
    });
  }

  Future<void> _create() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const _PostEventScreen()));
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final phase = tabPhase(loading: _loading, failed: _error != null, hasData: _events.isNotEmpty);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(ot('Events'), style: TextStyle(fontWeight: FontWeight.w800))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(ot('New draft')),
      ),
      body: phase == TabPhase.loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.primary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
                children: [
                  if (_error != null) ...[
                    TabErrorBanner(message: _error!, onRetry: _load),
                    const SizedBox(height: 16),
                  ],
                  if (phase == TabPhase.empty)
                    Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: TabEmptyMessage(
                        icon: AppIcons.calendarDays,
                        title: ot('No events yet'),
                        subtitle: ot('Save a draft, then publish it when the venue time is free'),
                      ),
                    )
                  else
                    for (final event in _events)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            onTap: () => context.push('/events/${event['id']}'),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  const MenuIcon(Icons.emoji_events_rounded),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text((event['title'] ?? ot('Event')).toString(),
                                            style: AppFonts.display(fontSize: 17, fontWeight: FontWeight.w900)),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          children: [
                                            StatusTag(eventKindLabel(event['kind']), tone: TagTone.brand),
                                            if (eventApprovalLabel(event) != null) StatusTag(eventApprovalLabel(event)!, tone: TagTone.due),
                                            StatusTag(
                                              eventStatusLabel(event['status']),
                                              tone: switch ('${event['status']}') {
                                                'published' => TagTone.free,
                                                'cancelled' => TagTone.due,
                                                _ => TagTone.muted,
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right, color: AppColors.textMuted),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
    );
  }
}

/// Sports for events: the venue sports plus ones that happen outside venues.
const _eventSports = [
  ('running', 'Running'),
  ('cycling', 'Cycling'),
  ('athletics', 'Athletics'),
];

/// Post a run, camp, trial or tournament. Venue is optional; a place (landmark) is enough.
class _PostEventScreen extends StatefulWidget {
  const _PostEventScreen();

  @override
  State<_PostEventScreen> createState() => _PostEventScreenState();
}

class _PostEventScreenState extends State<_PostEventScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _place = TextEditingController();
  final _fee = TextEditingController();
  final _spots = TextEditingController();
  final _prize = TextEditingController();
  final _sponsor = TextEditingController();
  String _kind = 'tournament';
  String _sport = 'cricket';
  DateTime? _day;
  TimeOfDay _from = const TimeOfDay(hour: 6, minute: 0);
  TimeOfDay _to = const TimeOfDay(hour: 9, minute: 0);
  int? _venueId;
  List<Map<String, dynamic>> _venues = const [];
  bool _payAtEvent = true;
  bool _public = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadVenues();
  }

  @override
  void dispose() {
    for (final c in [_title, _description, _place, _fee, _spots, _prize, _sponsor]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadVenues() async {
    final userId = context.read<AuthProvider>().userId;
    if (userId == null) return;
    try {
      final res = await Api().get('/courts', params: {'owner_id': userId});
      final rows = res.data is Map ? res.data['records'] : null;
      if (rows is List && mounted) {
        setState(() => _venues = rows.map((r) => Map<String, dynamic>.from(r as Map)).toList());
      }
    } catch (_) {
      // No venues is fine: an event can happen anywhere.
    }
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _day = picked);
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(context: context, initialTime: start ? _from : _to);
    if (picked != null) setState(() => start ? _from = picked : _to = picked);
  }

  Future<void> _save() async {
    final day = _day;
    if (day == null) {
      context.toastError(ot('Pick the day of the event.'));
      return;
    }
    final body = eventDraftBody(
      title: _title.text,
      sport: _sport,
      kind: _kind,
      description: _description.text,
      place: _place.text,
      prize: _prize.text,
      sponsor: _sponsor.text,
      visibility: _public ? 'public' : 'private',
      courtId: _venueId?.toString() ?? '',
      start: eventClock(day, _from.hour, _from.minute),
      end: eventClock(day, _to.hour, _to.minute),
    );
    if (body == null) {
      context.toastError(ot('Add a name, and make the end time later than the start.'));
      return;
    }
    if (_venueId == null && _place.text.trim().isEmpty) {
      context.toastError(ot('Add a place or pick one of your venues.'));
      return;
    }
    final entry = categoryBody(name: 'Entry', fee: _fee.text, capacity: _spots.text, payAtEvent: _payAtEvent);
    if (entry == null) {
      context.toastError(ot('Check the entry fee and spots.'));
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await Api().post('/tournaments', data: body);
      final id = res.data is Map ? res.data['id'] : null;
      // One open entry class, so players can register straight away.
      // The event already exists here: a failed class must not leave the form open for a duplicate save.
      String? classProblem;
      if (id == null) {
        classProblem = ot('The entry class was not added.');
      } else {
        try {
          await Api().post('/tournaments/$id/categories', data: entry);
        } catch (caught) {
          classProblem = Api.failureMessage(caught, fallback: ot('The entry class was not added.'));
        }
      }
      if (mounted) {
        if (classProblem == null) {
          context.toastSuccess(ot('Saved as a draft. Open it and tap Publish when ready.'));
        } else {
          context.toastError('Saved as a draft, but: $classProblem Open the event to add a category.');
        }
        Navigator.pop(context, true);
      }
    } catch (caught) {
      if (!mounted) return;
      setState(() => _saving = false);
      context.toastError(Api.failureMessage(caught, fallback: ot('The event could not be saved.')));
    }
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
      );

  @override
  Widget build(BuildContext context) {
    final sports = [
      for (final c in sportCategories.where((c) => c.id != 'All')) (c.id, c.label),
      ..._eventSports,
    ];
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(title: Text(ot('Post an event'), style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          _label(ot('What kind of event?')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in eventKinds.entries)
              ChoiceChip(
                label: Text(ot(k.value)),
                selected: _kind == k.key,
                onSelected: (_) => setState(() {
                  _kind = k.key;
                  if (k.key == 'run') _sport = 'running';
                }),
              ),
          ]),
          _label(ot('Name')),
          TextField(controller: _title, textCapitalization: TextCapitalization.words, decoration: InputDecoration(hintText: ot('Sivakasi 5K run'))),
          _label(ot('Sport')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (id, label) in sports)
              ChoiceChip(
                avatar: SportIcon(id, size: 18),
                label: Text(ot(label)),
                selected: _sport == id,
                onSelected: (_) => setState(() => _sport = id),
              ),
          ]),
          _label(ot('When')),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: _pickDay, child: Text(_day == null ? ot('Pick a day') : friendlyDay(_day!)))),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: () => _pickTime(true), child: Text(_from.format(context))),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('to')),
            OutlinedButton(onPressed: () => _pickTime(false), child: Text(_to.format(context))),
          ]),
          _label(ot('Where')),
          if (_venues.isNotEmpty) ...[
            DropdownButtonFormField<int?>(
              borderRadius: BorderRadius.circular(AppRadius.md),
              initialValue: _venueId,
              decoration: InputDecoration(labelText: ot('At one of your venues (optional)')),
              items: [
                DropdownMenuItem<int?>(value: null, child: Text(ot('Not at my venue'))),
                for (final v in _venues)
                  DropdownMenuItem<int?>(value: int.tryParse('${v['id']}'), child: Text('${v['name'] ?? ''}')),
              ],
              onChanged: (v) => setState(() => _venueId = v),
            ),
            const SizedBox(height: 8),
          ],
          TextField(controller: _place, decoration: InputDecoration(labelText: ot('Place or landmark'), hintText: ot('Starts at the bus stand'))),
          _label(ot('About it')),
          TextField(controller: _description, maxLines: 4, decoration: InputDecoration(hintText: ot('Distances, age groups, what to bring, what you get'))),
          _label(ot('Entry')),
          Row(children: [
            Expanded(child: TextField(controller: _fee, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ot('Fee'), prefixText: '₹ ', hintText: '0 for free'))),
            const SizedBox(width: 12),
            Expanded(child: TextField(controller: _spots, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ot('Spots'), hintText: ot('Blank for no limit')))),
          ]),
          const SizedBox(height: 8),
          TextField(controller: _prize, decoration: InputDecoration(labelText: ot('Prize (optional)'), hintText: '₹15,000 first prize and trophy')),
          TextField(controller: _sponsor, maxLength: 120, decoration: InputDecoration(labelText: ot('Sponsor (optional)'), hintText: ot('Who is backing this event'))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _payAtEvent,
            onChanged: (v) => setState(() => _payAtEvent = v),
            title: Text(ot('Collect the fee at the event')),
            subtitle: Text(ot('Players register now; you confirm each entry once paid')),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _public,
            onChanged: (v) => setState(() => _public = v),
            title: Text(ot('Show to players')),
            subtitle: Text(ot('Events away from your own venue go live after KoCourt checks them')),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary, minimumSize: const Size.fromHeight(52)),
            child: Text(_saving ? ot('Saving…') : ot('Save draft')),
          ),
        ],
      ),
    );
  }
}
