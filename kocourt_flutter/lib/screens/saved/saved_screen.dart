// Saved: the places the customer hearted, by section, with their offer and free time today, then the
// hours they asked us to watch ("Tell me when it frees up"). Design: the step 5 Saved board.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';

import '../../core/lang.dart';
import '../search/search_logic.dart' show resultHour;
import '../search/search_screen.dart' show SearchResultCard;
import 'saved_logic.dart';

class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  List<Map<String, dynamic>>? _places;
  List<Map<String, dynamic>> _watches = [];
  bool _failed = false;
  String _chip = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _rows(Object? v) => v is List ? [for (final r in v) if (r is Map) Map<String, dynamic>.from(r)] : [];

  Future<void> _load() async {
    final venues = context.read<VenueProvider>();
    final where = {if (venues.userLat != null && venues.userLng != null) ...{'lat': venues.userLat, 'lng': venues.userLng}};
    setState(() => _failed = false);
    try {
      final res = await Api().get('/favorites', params: {'full': 1, ...where});
      if (!mounted) return;
      setState(() => _places = _rows(res.data is Map ? res.data['places'] : null));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
    try {
      final res = await Api().get('/watches', quiet: true);
      if (mounted) setState(() => _watches = _rows(res.data is Map ? res.data['watches'] : null));
    } catch (_) {
      // Saved places still show without the watches.
    }
  }

  Future<void> _unsave(Map<String, dynamic> p) async {
    final auth = context.read<AuthProvider>();
    final venues = context.read<VenueProvider>();
    final id = int.tryParse('${p['id']}') ?? 0;
    if (auth.userId == null || id <= 0) return;
    setState(() => _places = [...?_places]..remove(p));
    await venues.toggleFavorite(id, auth.userId!);
    if (!mounted) return;
    context.toastInfo(tr('Removed from Saved'), actionLabel: tr('Undo'), onAction: () async {
      await venues.toggleFavorite(id, auth.userId!);
      if (mounted) _load();
    });
  }

  Future<void> _stop(Map<String, dynamic> w) async {
    setState(() => _watches = [..._watches]..remove(w));
    try {
      await Api().delete('/watches/${w['id']}');
    } catch (_) {
      if (mounted) _load();
    }
  }

  void _open(Map item) {
    final id = item['id'];
    if (item['page'] == 'court') {
      final hour = resultHour(item);
      context.push(hour == null ? '/courts/$id' : '/courts/$id?hour=$hour');
    } else {
      context.push('/places/$id');
    }
  }

  @override
  Widget build(BuildContext context) {
    final places = _places;
    final chips = places == null ? const <(String, String, int)>[] : savedChips(places);
    final shown = places == null ? const <Map<String, dynamic>>[] : savedIn(places, _chip);
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        title: Text(tr('Saved'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
          children: [
            Text(tr('Tap the heart on any place to keep it here.'), style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            if (_failed)
              _Note(text: tr("Couldn't load. Check your connection."), action: tr('Try again'), onAction: _load)
            else if (places == null)
              for (var i = 0; i < 3; i++)
                Container(height: 108, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(18)))
            else if (places.isEmpty)
              _Note(text: tr('Nothing saved yet.'), action: tr('Find places'), onAction: () => context.push('/search'))
            else ...[
              if (chips.length > 2)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final (key, label, n) in chips)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text('$label $n'),
                            selected: _chip == key,
                            onSelected: (_) => setState(() => _chip = key),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              for (final p in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Stack(
                    children: [
                      SearchResultCard(item: p, onTap: () => _open(p)),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton(
                          tooltip: tr('Remove from Saved'),
                          icon: const Icon(Icons.favorite_rounded, color: Color(0xFFE11D48)),
                          onPressed: () => _unsave(p),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (_watches.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(tr('Tell me when it frees up').toUpperCase(),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.textMuted)),
              const SizedBox(height: 8),
              for (final w in _watches) _WatchCard(watch: w, onStop: () => _stop(w), onOpen: () => context.push('/courts/${w['court_id']}?date=${w['day']}')),
              const SizedBox(height: 6),
              Text(tr('If someone cancels, we send you a message straight away. The first to book gets it.'),
                  style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.textSecondary)),
            ],
          ],
        ),
      ),
    );
  }
}

class _WatchCard extends StatelessWidget {
  const _WatchCard({required this.watch, required this.onStop, required this.onOpen});
  final Map<String, dynamic> watch;
  final VoidCallback onStop, onOpen;

  @override
  Widget build(BuildContext context) {
    final told = watchTold(watch);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
            child: Row(
              children: [
                Icon(told ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                    color: told ? AppColors.secondary : AppColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${watch['venue'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      Text(watchLine(watch), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: told ? const Color(0xFFE7F8F0) : AppColors.creamDeep,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(told ? tr('It freed up: book now') : tr('Watching'),
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: told ? const Color(0xFF15803D) : AppColors.primary)),
                      ),
                    ],
                  ),
                ),
                IconButton(tooltip: tr('Stop watching'), icon: const Icon(Icons.close_rounded), color: AppColors.textSecondary, onPressed: onStop),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.action, required this.onAction});
  final String text, action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: AppColors.textSecondary)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onAction, child: Text(action)),
          ],
        ),
      );
}
