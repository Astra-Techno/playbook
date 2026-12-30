import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sections_logic.dart';
import 'ghost_places.dart' show placesToShow;
import 'widgets/ghost_card.dart';
import '../places/places_body.dart';
import 'section_art.dart';
import 'for_you.dart' show ForYouHeading;
import 'section_landing.dart';
import '../../core/lang.dart';

/// The section of Home the customer last opened ('sports', 'venues', 'events'…), saved on
/// the device so Home opens where they left it.
final homeSection = ValueNotifier<String>('foryou');
const _sectionKey = 'home_section';

/// Home always opens on For you, the landing; a section is one tap away.
Future<void> loadHomeSection() async {
  homeSection.value = 'foryou';
}

Future<void> chooseHomeSection(String key) async {
  homeSection.value = key;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_sectionKey, key);
}

IconData sectionIcon(String key) => switch (key) {
  'foryou' => Icons.auto_awesome_outlined,
  'sports' => Icons.sports_tennis_rounded,
  'venues' => Icons.celebration_outlined,
  'events' => Icons.room_service_outlined,
  'vehicles' => Icons.two_wheeler_rounded,
  'home' => Icons.home_repair_service_outlined,
  'beauty' => Icons.face_retouching_natural_outlined,
  'health' => Icons.local_hospital_outlined,
  'learning' => Icons.school_outlined,
  'repairs' => Icons.handyman_outlined,
  'pets' => Icons.pets_rounded,
  _ => Icons.storefront_outlined,
};

/// The sections with businesses near the customer, for the menu and the landings.
class HomeSections extends ChangeNotifier {
  List<Map<String, dynamic>> sections = sectionRows(null);
  /// Home's rows across every section (GET /explore/near): the best liked, and those with room today.
  List<Map<String, dynamic>> popular = const [];
  List<Map<String, dynamic>> freeNow = const [];
  /// The rest of Home (GET /explore/home): admin banners and collections, trending and top rated.
  List<Map<String, dynamic>> banners = const [];
  List<Map<String, dynamic>> collections = const [];
  List<Map<String, dynamic>> trending = const [];
  List<Map<String, dynamic>> topRated = const [];
  /// Offers anyone can use at places near the customer, ending soonest first (GET /offers/near).
  List<Map<String, dynamic>> offers = const [];
  bool loaded = false;
  String? _asked;

  Future<void> load(double? lat, double? lng) async {
    final key = '$lat,$lng';
    if (_asked == key) return;
    _asked = key;
    try {
      final res = await Api().get(
        '/explore/sections',
        params: {
          if (lat != null && lng != null) ...{'lat': lat, 'lng': lng},
        },
      );
      sections = sectionRows(res.data);
    } catch (_) {
      // Keep what we have: at least Sports.
    }
    try {
      final res = await Api().get(
        '/explore/near',
        params: {
          if (lat != null && lng != null) ...{'lat': lat, 'lng': lng},
        },
      );
      final near = nearRows(res.data);
      popular = near.popular;
      freeNow = near.freeNow;
    } catch (_) {
      // Home falls back to the courts it already has.
    }
    try {
      final res = await Api().get(
        '/explore/home',
        params: {
          if (lat != null && lng != null) ...{'lat': lat, 'lng': lng},
        },
        quiet: true,
      );
      final home = homeRows(res.data);
      banners = home.banners;
      collections = home.collections;
      trending = home.trending;
      topRated = home.topRated;
    } catch (_) {
      // Home shows its built-in banners and leaves these rows out.
    }
    try {
      final res = await Api().get(
        '/offers/near',
        params: {
          if (lat != null && lng != null) ...{'lat': lat, 'lng': lng},
        },
        quiet: true,
      );
      final list = res.data is Map ? res.data['offers'] : null;
      offers = [for (final o in (list is List ? list : const [])) if (o is Map) Map<String, dynamic>.from(o)];
    } catch (_) {
      // No offers row.
    }
    loaded = true;
    if (homeSection.value != 'foryou') homeSection.value = pickSection(homeSection.value, sections);
    notifyListeners();
  }

  Map<String, dynamic>? find(String key) => sections.where((s) => s['key'] == key).firstOrNull;
}

/// The main menu: one tile per section near the customer. Tapping opens that section's landing.
class SectionMenu extends StatefulWidget {
  const SectionMenu({super.key, required this.sections});
  final HomeSections sections;

  @override
  State<SectionMenu> createState() => _SectionMenuState();
}

class _SectionMenuState extends State<SectionMenu> {
  static double get _tile => (inTamil ? 84 : 72) + 8.0; // tile width + 8 padding
  final _scroll = ScrollController();
  String? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the chosen section into view, e.g. Classes saved from last time, off to the right.
  void _reveal(List<Map<String, dynamic>> rows) {
    final key = homeSection.value;
    if (_shown == key) return;
    final i = rows.indexWhere((s) => s['key'] == key);
    if (i < 0) return; // not in the menu yet: try again once the sections arrive
    _shown = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      final left = 16 + i * _tile, right = left + _tile;
      if (left >= p.pixels && right <= p.pixels + p.viewportDimension) return;
      final target = (left - (p.viewportDimension - _tile) / 2).clamp(0.0, p.maxScrollExtent);
      _scroll.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final sections = widget.sections;
    final brand = context.brand;
    return ListenableBuilder(
      listenable: Listenable.merge([sections, homeSection]),
      builder: (context, _) {
        // For you comes first, so the landing is always one tap back.
        final rows = [<String, dynamic>{'key': 'foryou'}, ...sections.sections];
        _reveal(rows);
        return SizedBox(
          height: inTamil ? 100 : 96,
          child: ListView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            children: [
              for (final s in rows)
                Builder(
                  builder: (context) {
                    final key = '${s['key']}';
                    final on = homeSection.value == key;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Semantics(
                        button: true,
                        selected: on,
                        identifier: 'section_$key',
                        label: sectionTab(key),
                        excludeSemantics: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            if (on) return;
                            HapticFeedback.selectionClick();
                            chooseHomeSection(key);
                          },
                          // The section's drawing on its lavender square, the name under it, and a
                          // short bar under the chosen one: light, like a tab, not a solid block.
                          child: SizedBox(
                            // Tamil words are longer: a wider tile keeps each on whole lines.
                            width: inTamil ? 84 : 72,
                            child: Column(
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  width: 54,
                                  height: 54,
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: on ? brand.primary : Colors.transparent, width: 2),
                                  ),
                                  child: SectionArt(
                                    sectionKey: key,
                                    fallbackIcon: sectionIcon(key),
                                    radius: 13,
                                    padding: 5,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  sectionTab(key),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  style: TextStyle(
                                    fontSize: inTamil ? 10.5 : 11.5,
                                    height: 1.15,
                                    fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                                    color: on ? brand.primary : AppColors.playerInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

/// What is coming up for the customer, across every kind of booking: things to act on
/// (a price to pay, a balance due) first, then the next bookings. Hidden when there is none.
class UpcomingStrip extends StatefulWidget {
  const UpcomingStrip({super.key});

  @override
  State<UpcomingStrip> createState() => _UpcomingStripState();
}

class _UpcomingStripState extends State<UpcomingStrip> {
  List<Map<String, dynamic>> _items = const [];
  bool _signedIn = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final signedIn = context.watch<AuthProvider>().isLoggedIn;
    if (signedIn != _signedIn) {
      _signedIn = signedIn;
      if (signedIn) {
        _load();
      } else {
        _items = const [];
      }
    }
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/explore/upcoming');
      if (mounted) setState(() => _items = upcomingRows(res.data));
    } catch (_) {
      // Nothing to show: Home goes on without the strip.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_signedIn || _items.isEmpty) return const SizedBox.shrink();
    final brand = context.brand;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForYouHeading(tr('Upcoming'), link: tr('All bookings'), onLink: () => context.push('/bookings')),
        SizedBox(
          height: 80,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: _items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final item = _items[i];
              final c = upcomingCard(item);
              final start = DateTime.tryParse('${item['start'] ?? ''}'.replaceFirst(' ', 'T'));
              final accent = c.urgent ? AppColors.accentDark : brand.primary;
              return Semantics(
                button: true,
                label: '${c.top}, ${c.title}, ${c.line}',
                excludeSemantics: true,
                child: Material(
                  color: c.urgent ? const Color(0xFFFFF4DF) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: c.route == null ? null : () => context.push(c.route!).then((_) => _load()),
                    child: Container(
                      width: 272,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: c.urgent ? AppColors.accentDark.withValues(alpha: 0.45) : AppColors.playerBorder),
                      ),
                      child: Row(
                        children: [
                          // A ticket stub: the day and month, in navy, or amber when it needs the customer.
                          Container(
                            width: 54,
                            height: 58,
                            decoration: BoxDecoration(color: c.urgent ? AppColors.amber : brand.primary, borderRadius: BorderRadius.circular(13)),
                            child: start == null
                                ? Icon(Icons.receipt_long_rounded, color: c.urgent ? brand.primary : AppColors.amber)
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text('${start.day}',
                                          style: TextStyle(fontSize: 21, height: 1.05, fontWeight: FontWeight.w800, color: c.urgent ? brand.primary : Colors.white)),
                                      Text(DateFormat('MMM').format(start).toUpperCase(),
                                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: c.urgent ? brand.primary : AppColors.amber)),
                                    ],
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(c.top, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: accent)),
                                Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: brand.ink)),
                                if (c.line.isNotEmpty)
                                  Text(c.line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted, size: 20),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// On the Sports landing: games, events and classes, which used to be the Play tab.
class PlayEntryTile extends StatelessWidget {
  const PlayEntryTile({super.key});

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Semantics(
        button: true,
        identifier: 'play_entry',
        label: tr('Games, events and classes'),
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => context.push('/play'),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.playerBorder),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                  child: Icon(AppIcons.users, color: brand.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Games, events and classes'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text(tr('Join a game, find a tournament or a coach'), style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Google Maps places of one section near the customer that are not on KoCourt yet
/// (GET /nearby-places?section=…). The server searches Google the first time an area's
/// section is opened, then keeps the results.
Future<List<Map<String, dynamic>>> fetchSectionPlaces(BuildContext context, String section) async {
  final venues = context.read<VenueProvider>();
  final auth = context.read<AuthProvider>();
  if (venues.userLat == null || venues.userLng == null) return const [];
  final res = await Api().get(
    '/nearby-places',
    params: {'lat': venues.userLat, 'lng': venues.userLng, 'section': section, if (auth.isLoggedIn) 'user_id': auth.userId},
  );
  final list = res.data is Map ? res.data['places'] : null;
  return [
    for (final p in (list is List ? list : const []))
      if (p is Map) Map<String, dynamic>.from(p),
  ];
}

/// A section's landing below the menu, laid out like Sports: a search, what is free and
/// popular, the customer's bookings, then the businesses on KoCourt near them (to book or send
/// an enquiry) by kind, and the ones on Google Maps that are not on KoCourt yet.
class SectionLanding extends StatefulWidget {
  const SectionLanding({super.key, required this.section});
  final Map<String, dynamic> section;

  @override
  State<SectionLanding> createState() => _SectionLandingState();
}

class _SectionLandingState extends State<SectionLanding> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    final key = '${section['key']}';
    final kinds = sectionKinds(section);
    final label = section['label'] != null ? trLabel(section) : sectionTab(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kinds.isNotEmpty) ...[
          SectionSearchBar(controller: _search, hint: trf('Search {0}…', [label.toLowerCase()]), onChanged: (v) => setState(() => _query = v)),
          SectionHighlights(key: ValueKey('highlights_$key'), section: key, label: label),
          PlacesBody(key: ValueKey('places_${key}_${kinds.join(',')}'), services: key != 'venues', kinds: kinds, query: _query),
        ] else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppFonts.display(fontSize: 22)),
                const SizedBox(height: 4),
                Text(tr('Nothing here takes bookings on KoCourt near you yet.'), style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
              ],
            ),
          ),
        SectionGhostList(key: ValueKey('ghost_$key'), section: key, heading: kinds.isNotEmpty),
      ],
    );
  }
}

/// The search at the top of a section, as on Sports: narrows the list below by name or place.
class SectionSearchBar extends StatelessWidget {
  const SectionSearchBar({super.key, required this.controller, required this.hint, required this.onChanged});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Container(
        height: 50,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(25), border: Border.all(color: AppColors.playerBorder)),
        child: Row(
          children: [
            const Padding(padding: EdgeInsets.only(left: 16), child: Icon(AppIcons.search, size: 20, color: AppColors.textMuted)),
            Expanded(
              child: TextField(
                controller: controller,
                onChanged: onChanged,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: const TextStyle(color: AppColors.textDisabled, fontWeight: FontWeight.w500, fontSize: 14),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                ),
              ),
            ),
            if (controller.text.isNotEmpty)
              IconButton(
                tooltip: tr('Clear'),
                icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Up to five places of [section] that are not on KoCourt, with a filter by kind and a link to all.
class SectionGhostList extends StatefulWidget {
  const SectionGhostList({super.key, required this.section, this.heading = true});
  final String section;

  /// With its own "Not on KoCourt yet" heading (when KoCourt businesses are listed above it).
  final bool heading;

  @override
  State<SectionGhostList> createState() => _SectionGhostListState();
}

class _SectionGhostListState extends State<SectionGhostList> {
  List<Map<String, dynamic>>? _places;
  String? _kind;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<Map<String, dynamic>> found = const [];
    try {
      found = await fetchSectionPlaces(context, widget.section);
    } catch (_) {
      // Shown as "nothing found" below.
    }
    if (mounted) setState(() => _places = found);
  }

  @override
  Widget build(BuildContext context) {
    final venues = context.watch<VenueProvider>();
    final all = _places;
    if (all == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final kinds = <String, String>{for (final p in all) '${p['type']}': '${p['kind_label'] ?? p['type']}'};
    final places = placesToShow(
      [
        for (final p in all)
          if (_kind == null || p['type'] == _kind) p,
      ],
      venues.userLat,
      venues.userLng,
    );
    final shown = places.take(5).toList();
    return Container(
      margin: EdgeInsets.only(top: widget.heading ? 24 : 12),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      color: widget.heading ? AppColors.surfaceDim : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.heading) ...[
            Text(tr('Not on KoCourt yet'), style: AppFonts.display(fontSize: 18)),
            const SizedBox(height: 2),
            const Text(
              "You can't book these here. Call them, or ask them to join so you can book next time.",
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
          ] else if (all.isNotEmpty) ...[
            Text(
              tr('On Google Maps near you. Call them, or ask them to join so you can book next time.'),
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
          ],
          if (kinds.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (k, label) in [(null, tr('All')), ...kinds.entries.map((e) => (e.key, e.value))])
                    Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 10),
                      child: ChoiceChip(label: Text(label), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
                    ),
                ],
              ),
            ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                venues.userLat == null ? tr('Set your location to see places near you.') : tr('Nothing found near you yet.'),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final p in shown) ...[GhostRow(place: p), const SizedBox(height: 10)],
          if (places.length > shown.length)
            TextButton(
              onPressed: () => context.push('/not-on-kocourt?section=${widget.section}'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 44), padding: EdgeInsets.zero),
              child: Text(trf('See all {0} places', [places.length]), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}
