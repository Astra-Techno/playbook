import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

/// One event as a KoCard: kind and time, title, where, fee.
class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.event});
  final Map<String, dynamic> event;

  @override
  Widget build(BuildContext context) {
    final start = DateTime.tryParse('${event['start_time'] ?? ''}');
    final where = [event['place'], event['venue_name']].where((v) => '${v ?? ''}'.isNotEmpty).join(' · ');
    return KoCard(
      sport: event['sport'],
      kicker: [eventKindLabel(event['kind']), if (start != null) '${friendlyDay(start)} ${clock(start)}'].join(' · '),
      title: '${event['title'] ?? ''}',
      meta: where,
      badge: eventFeeLabel(event['min_fee']),
      onTap: () => context.push('/events/${event['id']}'),
    );
  }
}

Future<List<Map<String, dynamic>>> fetchEvents({String? kind}) async {
  final res = await Api().get('/events', params: {'kind': ?kind});
  final rows = res.data is Map ? res.data['events'] : null;
  return rows is List ? rows.map((r) => Map<String, dynamic>.from(r as Map)).toList() : const [];
}

/// Home strip: upcoming events, hidden when there are none.
class EventsStrip extends StatefulWidget {
  const EventsStrip({super.key});

  @override
  State<EventsStrip> createState() => _EventsStripState();
}

class _EventsStripState extends State<EventsStrip> {
  List<Map<String, dynamic>> _events = const [];

  @override
  void initState() {
    super.initState();
    fetchEvents().then((rows) {
      if (mounted) setState(() => _events = rows.take(6).toList());
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_events.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(child: Text('Events near you', style: AppFonts.display(fontSize: 18))),
                TextButton(onPressed: () => context.push('/events'), child: const Text('See all')),
              ],
            ),
          ),
          SizedBox(
            height: 150,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _events.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => SizedBox(width: 280, child: EventCard(event: _events[i])),
            ),
          ),
        ],
      ),
    );
  }
}

/// All upcoming events, filtered by kind.
class EventsScreen extends StatefulWidget {
  /// Inside the Play tab: no app bar of its own.
  final bool embedded;
  const EventsScreen({super.key, this.embedded = false});

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  String? _kind;
  List<Map<String, dynamic>> _events = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await fetchEvents(kind: _kind);
      if (mounted) {
        setState(() {
          _events = rows;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = Api.failureMessage(error, fallback: 'Could not load events.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  void _pick(String? kind) {
    _kind = kind;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: widget.embedded ? null : AppBar(title: const Text('Events')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(label: const Text('All'), selected: _kind == null, onSelected: (_) => _pick(null)),
              for (final k in eventKinds.entries)
                ChoiceChip(label: Text(k.value), selected: _kind == k.key, onSelected: (_) => _pick(k.key)),
            ]),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.error))
            else if (_events.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 60),
                child: Text('No events coming up. Check back soon.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
              )
            else
              for (final e in _events) Padding(padding: const EdgeInsets.only(bottom: 12), child: EventCard(event: e)),
          ],
        ),
      ),
    );
  }
}
