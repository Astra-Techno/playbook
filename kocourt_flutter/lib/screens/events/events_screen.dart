import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

/// One event as a KoCard: kind and time, title, where, fee.
class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.event, this.badge, this.onReturn});
  final Map<String, dynamic> event;

  /// Runs when the player comes back from the event page, e.g. to reload their entries.
  final VoidCallback? onReturn;

  /// Replaces the fee, e.g. "You're in" on the player's own entries.
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final start = DateTime.tryParse('${event['start_time'] ?? ''}');
    final where = [event['place'], event['venue_name']].where((v) => '${v ?? ''}'.isNotEmpty).join(' · ');
    return KoCard(
      sport: event['sport'],
      kicker: [tr(eventKindLabel(event['kind'])), if (start != null) '${trDay(start)} ${clock(start)}'].join(' · '),
      title: '${event['title'] ?? ''}',
      meta: where,
      badge: badge ?? eventFeeLabel(event['min_fee']),
      onTap: () async {
        await context.push('/events/${event['id']}');
        onReturn?.call();
      },
    );
  }
}

/// Short label for the player's own entry on an event card.
String entryBadge(Object? state) => switch ('${state ?? ''}') {
      'confirmed' => "You're in",
      'waitlisted' => tr('Waitlist'),
      'pending' => tr('Payment due'), // seat held until the entry fee is paid on the event page
      'pending_approval' => tr('Awaiting approval'),
      _ => tr('Pending'),
    };

Future<List<Map<String, dynamic>>> fetchEvents({String? kind, bool mine = false}) async {
  final res = await Api().get(mine ? '/events/mine' : '/events', params: {'kind': ?kind});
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
                Expanded(child: Text(tr('Events near you'), style: AppFonts.display(fontSize: 18))),
                TextButton(onPressed: () => context.push('/events'), child: Text(tr('See all'))),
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
  List<Map<String, dynamic>> _mine = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    if (context.read<AuthProvider>().isLoggedIn) {
      // Entries are a bonus row; the list still works if they fail to load.
      fetchEvents(mine: true).then((rows) {
        if (mounted) setState(() => _mine = rows);
      }).catchError((_) {});
    }
    try {
      final rows = await fetchEvents(kind: _kind);
      if (mounted) {
        setState(() {
          _events = rows;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = Api.failureMessage(error, fallback: tr('Could not load events.')));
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
      backgroundColor: AppColors.playerSurface,
      appBar: widget.embedded ? null : AppBar(title: Text(tr('Events'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_mine.isNotEmpty) ...[
              Text(tr('Your entries'), style: AppFonts.display(fontSize: 18)),
              const SizedBox(height: 10),
              for (final e in _mine)
                Padding(padding: const EdgeInsets.only(bottom: 12), child: EventCard(event: e, badge: eventTakenDown(e) ? tr('Taken down') : entryBadge(e['my_state']), onReturn: _load)),
              const SizedBox(height: 8),
              Text(tr('All events'), style: AppFonts.display(fontSize: 18)),
              const SizedBox(height: 10),
            ],
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(label: Text(tr('All')), selected: _kind == null, onSelected: (_) => _pick(null)),
              for (final k in eventKinds.entries)
                ChoiceChip(label: Text(tr(k.value)), selected: _kind == k.key, onSelected: (_) => _pick(k.key)),
            ]),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(padding: EdgeInsets.all(40), child: AppLoader())
            else if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.error))
            else if (_events.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 60),
                child: Text(tr('No events coming up. Check back soon.'), textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary)),
              )
            else
              for (final e in _events) Padding(padding: const EdgeInsets.only(bottom: 12), child: EventCard(event: e, onReturn: _load)),
          ],
        ),
      ),
    );
  }
}
