import '../saved/book_again_card.dart';
import 'dart:async';
import 'dart:ui';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart' as geocoding;
import 'package:shimmer/shimmer.dart';
import '../court_details/court_details_screen.dart';
import '../notifications/notifications_screen.dart';
import 'widgets/venue_card.dart';
import 'ghost_places.dart';
import 'widgets/ghost_card.dart';
import 'widgets/sport_chips.dart';
import 'widgets/next_game_card.dart' show PlayersWantedTile;
import 'widgets/free_now_stack.dart';
import 'widgets/play_time_chips.dart';
import 'widgets/crew_card.dart';
import 'widgets/day_strip.dart' show DayStripLegend;
import 'home_logic.dart';
import '../events/events_screen.dart';
import 'home_sections.dart';
import 'home_rows.dart';
import 'for_you.dart';
import 'sections_logic.dart' show freeWhenLine, nearKind, nearPriceLine, sectionGreeting, sectionTab;
import '../../core/lang.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  // A section's own search (Halls, Beauty, …), at the same place as Sports' search.
  final _sectionSearch = TextEditingController();
  String _sectionQuery = '';
  String _searchSection = '';
  String _locationLabel = 'All Venues';
  bool _locating = false;

  int _unreadNotifications = 0;
  // Day strips (GET /courts/day-strip) per date, then per venue id.
  final Map<String, Map<String, String>> _strips = {};
  final Set<String> _stripsAsked = {};
  // Hour each strip starts at, per date then venue id (5 AM for a venue that opens at 5).
  final Map<String, Map<String, int>> _stripFirst = {};
  // The sections with businesses near the customer: the main menu.
  final _sections = HomeSections();
  final _scroll = ScrollController();
  // The page's top header, measured by the status bar strip.
  final _headerKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _detectLocation();
    _loadNotificationCount();
    playTimeChoice.addListener(_onPlayTime);
    homeSection.addListener(_onPlayTime);
    loadHomeSection();
    final venues = context.read<VenueProvider>();
    _sections.load(venues.userLat, venues.userLng);
  }

  void _onPlayTime() {
    if (!mounted) return;
    // A new section starts with an empty search.
    if (_searchSection != homeSection.value) {
      _searchSection = homeSection.value;
      _sectionSearch.clear();
      _sectionQuery = '';
    }
    setState(() {});
  }

  /// The search under the header: Sports searches venues (with filters); a section narrows its list.
  Widget _buildTopSearch() {
    final key = homeSection.value;
    if (key == 'sports') return _buildSearchBar();
    final section = _sections.find(key);
    final label = section != null && section['label'] != null ? trLabel(section) : sectionTab(key);
    return SectionSearchBar(
      controller: _sectionSearch,
      hint: trf('Search {0}…', [label.toLowerCase()]),
      onChanged: (v) => setState(() => _sectionQuery = v),
    );
  }

  @override
  void dispose() {
    playTimeChoice.removeListener(_onPlayTime);
    homeSection.removeListener(_onPlayTime);
    _sections.dispose();
    _scroll.dispose();
    _debounce?.cancel();
    _searchController.dispose();
    _sectionSearch.dispose();
    super.dispose();
  }

  /// Fetches strips for [ids] on [date] that are not loaded or asked for yet (8 per call).
  void _ensureStrips(String date, Iterable<Object?> ids) {
    final missing = [for (final id in ids) if (!_stripsAsked.contains('$date|$id')) '$id'];
    for (var i = 0; i < missing.length; i += 8) {
      final chunk = missing.sublist(i, i + 8 > missing.length ? missing.length : i + 8);
      _stripsAsked.addAll(chunk.map((id) => '$date|$id'));
      Api().get('/courts/day-strip', params: {'ids': chunk.join(','), 'date': date, 'from': 'auto'}).then((res) {
        final raw = res.data['strips'];
        if (!mounted || raw is! Map) return;
        final firsts = res.data['first_hours'];
        final fallback = int.tryParse('${res.data['first_hour'] ?? 6}') ?? 6;
        setState(() {
          (_strips[date] ??= {}).addAll({for (final e in raw.entries) '${e.key}': '${e.value}'});
          (_stripFirst[date] ??= {}).addAll({
            for (final e in raw.entries)
              '${e.key}': firsts is Map ? (int.tryParse('${firsts[e.key]}') ?? fallback) : fallback,
          });
        });
      }).catchError((_) {
        // Strips are a hint; cards still work without them. Allow a retry later.
        _stripsAsked.removeAll(chunk.map((id) => '$date|$id'));
      });
    }
  }

  Future<void> _loadNotificationCount() async {
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) return;
    try {
      // Same list and server count as the notifications screen (the old feed stopped at 20 rows).
      final res = await Api().get('/notifications/list');
      final unread = int.tryParse('${res.data['unread_count'] ?? 0}') ?? 0;
      if (mounted) setState(() => _unreadNotifications = unread);
    } catch (_) {}
  }

  Future<void> _detectLocation() async {
    setState(() => _locating = true);
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (!mounted) return;
      if (perm == LocationPermission.denied) {
        perm = await askInTurn(Geolocator.requestPermission);
        if (!mounted) return;
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _loadVenues();
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 8)),
      );
      if (!mounted) return;
      final venues = context.read<VenueProvider>();
      venues.setLocation(pos.latitude, pos.longitude);
      _sections.load(pos.latitude, pos.longitude);
      // Reverse geocode to get city name
      try {
        final placemarks = await geocoding.Geocoding().placemarkFromCoordinates(pos.latitude, pos.longitude);
        if (!mounted) return;
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          final city = p.locality ?? p.subAdministrativeArea ?? p.administrativeArea ?? '';
          final area = p.subLocality ?? '';
          setState(() => _locationLabel = area.isNotEmpty ? '$area, $city' : city);
        }
      } catch (_) {
        if (mounted) setState(() => _locationLabel = tr('Near You'));
      }
      if (!mounted) return;
      venues.fetchVenues();
      venues.fetchGhostPlaces(userId: context.read<AuthProvider>().userId);
      _loadFavorites();
    } catch (_) {
      _loadVenues();
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _loadVenues() {
    if (!mounted) return;
    context.read<VenueProvider>().fetchVenues();
  }

  void _loadFavorites() {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    if (auth.isLoggedIn) {
      context.read<VenueProvider>().fetchFavorites(auth.userId!);
    }
  }

  Timer? _debounce;

  Future<List<Map<String, dynamic>>> _searchNominatim(String query) async {
    try {
      final res = await Dio().get(
        'https://nominatim.openstreetmap.org/search',
        queryParameters: {
          'q': query,
          'format': 'json',
          'addressdetails': '1',
          'limit': '8',
          'countrycodes': 'in',
        },
        options: Options(headers: {'User-Agent': 'KoCourt-App/1.0'}),
      );
      return List<Map<String, dynamic>>.from(
        (res.data as List).map((e) => Map<String, dynamic>.from(e)),
      );
    } catch (_) {
      return [];
    }
  }

  String _formatPlaceName(Map<String, dynamic> place) {
    final addr = place['address'] as Map<String, dynamic>? ?? {};
    final city = addr['city'] ?? addr['town'] ?? addr['village'] ?? addr['county'] ?? '';
    final state = addr['state'] ?? '';
    if (city.toString().isNotEmpty && state.toString().isNotEmpty) return '$city, $state';
    final display = place['display_name'] ?? '';
    final parts = display.toString().split(',');
    return parts.take(2).join(',').trim();
  }

  void _showLocationPicker() {
    final controller = TextEditingController();
    List<Map<String, dynamic>> suggestions = [];
    bool searching = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            void selectPlace(Map<String, dynamic> place) {
              final lat = double.tryParse(place['lat'].toString()) ?? 0;
              final lng = double.tryParse(place['lon'].toString()) ?? 0;
              final venues = context.read<VenueProvider>();
              venues.setSearchText('');
              venues.setLocation(lat, lng);
              _sections.load(lat, lng);
              venues.fetchVenues();
              venues.fetchGhostPlaces(userId: context.read<AuthProvider>().userId);
              setState(() => _locationLabel = _formatPlaceName(place));
              Navigator.pop(ctx);
            }

            return Container(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40, height: 4,
                        decoration: BoxDecoration(color: AppColors.textDisabled, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(tr('Change Location'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 16),
                    TextField(
                      controller: controller,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: tr('Search city or area...'),
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: searching
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: AppSpinner(size: 18),
                              )
                            : null,
                        filled: true,
                        fillColor: AppColors.surfaceDim,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      ),
                      onChanged: (val) {
                        _debounce?.cancel();
                        if (val.trim().length < 2) {
                          setSheetState(() => suggestions = []);
                          return;
                        }
                        _debounce = Timer(const Duration(milliseconds: 400), () async {
                          if (!ctx.mounted) return;
                          setSheetState(() => searching = true);
                          final results = await _searchNominatim(val.trim());
                          if (ctx.mounted) {
                            setSheetState(() {
                              suggestions = results;
                              searching = false;
                            });
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    // Use current location
                    GestureDetector(
                      onTap: () {
                        _debounce?.cancel();
                        Navigator.pop(ctx);
                        _detectLocation();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Container(
                              width: 36, height: 36,
                              decoration: BoxDecoration(
                                color: AppColors.playerPrimary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.my_location, size: 18, color: AppColors.playerPrimary),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(tr('Use current location'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                  SizedBox(height: 2),
                                  Text(tr('Detect via GPS'), style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                                ],
                              ),
                            ),
                            Icon(AppIcons.chevronRight, size: 16, color: AppColors.textDisabled),
                          ],
                        ),
                      ),
                    ),
                    if (suggestions.isNotEmpty) ...[
                      Divider(height: 1, color: AppColors.playerBorder),
                      const SizedBox(height: 4),
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: suggestions.length,
                          itemBuilder: (_, i) {
                            final place = suggestions[i];
                            final display = place['display_name']?.toString() ?? '';
                            final parts = display.split(',');
                            final title = parts.isNotEmpty ? parts.first.trim() : display;
                            final subtitle = parts.length > 1 ? parts.sublist(1).take(3).join(',').trim() : '';
                            final type = place['type']?.toString() ?? '';

                            return InkWell(
                              onTap: () {
                                _debounce?.cancel();
                                selectPlace(place);
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 32, height: 32,
                                      decoration: BoxDecoration(
                                        color: AppColors.playerSurface,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        type == 'city' || type == 'town' ? Icons.location_city : AppIcons.mapPin,
                                        size: 16,
                                        color: AppColors.playerPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                                          if (subtitle.isNotEmpty)
                                            Text(subtitle, style: const TextStyle(fontSize: 12, color: AppColors.textMuted), overflow: TextOverflow.ellipsis),
                                        ],
                                      ),
                                    ),
                                    Icon(AppIcons.chevronRight, size: 14, color: AppColors.textDisabled),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showFilterSheet() {
    final venues = context.read<VenueProvider>();
    double minPrice = venues.minPrice;
    double maxPrice = venues.maxPrice;
    double minRating = venues.minRating;
    String sortBy = venues.sortBy;
    int radius = venues.selectedRadius;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Padding(
                padding: EdgeInsets.only(
                  left: 24, right: 24, top: 16,
                  bottom: MediaQuery.of(ctx).padding.bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40, height: 4,
                        decoration: BoxDecoration(color: AppColors.textDisabled, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(tr('Filters'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                        GestureDetector(
                          onTap: () {
                            setSheetState(() {
                              minPrice = 0; maxPrice = 10000; minRating = 0; sortBy = 'distance'; radius = 25;
                            });
                          },
                          child: Text(tr('Reset'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.playerPrimary)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // Sort by
                    Text(tr('SORT BY'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 1.5)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        ('distance', tr('Nearest')),
                        ('price_low', tr('Price: Low')),
                        ('price_high', tr('Price: High')),
                        ('rating', tr('Top Rated')),
                      ].map((e) {
                        final selected = sortBy == e.$1;
                        return GestureDetector(
                          onTap: () => setSheetState(() => sortBy = e.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: selected ? AppColors.playerPrimary : AppColors.playerSurface,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(e.$2, style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : AppColors.textSecondary,
                            )),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 24),

                    // Price range
                    Text('PRICE RANGE  \u20B9${minPrice.toInt()} - \u20B9${maxPrice.toInt()}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 1.5)),
                    const SizedBox(height: 4),
                    RangeSlider(
                      values: RangeValues(minPrice, maxPrice),
                      min: 0, max: 10000, divisions: 100,
                      activeColor: AppColors.playerPrimary,
                      inactiveColor: AppColors.surfaceDim,
                      onChanged: (v) => setSheetState(() { minPrice = v.start; maxPrice = v.end; }),
                    ),
                    const SizedBox(height: 16),

                    // Min rating
                    Text('MINIMUM RATING  ${minRating > 0 ? '${minRating.toStringAsFixed(0)}+ stars' : 'Any'}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 1.5)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [0.0, 3.0, 3.5, 4.0, 4.5].map((r) {
                        final selected = minRating == r;
                        final label = r == 0 ? tr('Any') : '${r.toStringAsFixed(r == r.roundToDouble() ? 0 : 1)}+';
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () => setSheetState(() => minRating = r),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: selected ? AppColors.playerPrimary : AppColors.playerSurface,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (r > 0) ...[
                                    Icon(Icons.star_rounded, size: 13, color: selected ? Colors.white : AppColors.accent),
                                    const SizedBox(width: 3),
                                  ],
                                  Text(label, style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700,
                                    color: selected ? Colors.white : AppColors.textSecondary,
                                  )),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 24),

                    // Distance
                    Text('SEARCH RADIUS  ${radius} km',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 1.5)),
                    const SizedBox(height: 4),
                    Slider(
                      value: radius.toDouble(),
                      min: 5, max: 100, divisions: 19,
                      activeColor: AppColors.playerPrimary,
                      inactiveColor: AppColors.surfaceDim,
                      onChanged: (v) => setSheetState(() => radius = v.round()),
                    ),
                    const SizedBox(height: 24),

                    // Apply
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        onPressed: () {
                          final v = context.read<VenueProvider>();
                          v.setRadius(radius);
                          v.setFilters(minPrice: minPrice, maxPrice: maxPrice, minRating: minRating, sortBy: sortBy);
                          Navigator.pop(ctx);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.playerPrimary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          elevation: 0,
                        ),
                        child: Text(tr('Apply Filters'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: StatusBarScrim(
        headerColor: null, // the header is white, like the page
        headerKey: _headerKey,
        scroll: _scroll,
        child: RefreshIndicator(
        onRefresh: () async {
          await _detectLocation();
        },
        // Start below the navy header, not on top of it, and settle in the content.
        edgeOffset: _headerHeight(),
        displacement: 64,
        color: AppColors.playerPrimary,
        child: CustomScrollView(
          controller: _scroll,
          // The header stays put while pulling, so the refresh spinner comes out from under it.
          physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
          cacheExtent: 500,
          slivers: [
            if (homeSection.value == forYouKey) ..._forYou() else ...[
            _buildHeader(),
            // Search first, under the greeting, the same on every section.
            // Greeting, search and the section row, on white like the page below.
            SliverToBoxAdapter(
              child: Container(
                color: Colors.white,
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(children: [
                  ListenableBuilder(listenable: _sections, builder: (_, _) => _buildTopSearch()),
                  SectionMenu(sections: _sections),
                ]),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
            // What's coming up, across every kind of booking, before anything to browse.
            const SliverToBoxAdapter(child: UpcomingStrip()),
            if (homeSection.value == 'sports') const SliverToBoxAdapter(child: BookAgainCard()),
            if (homeSection.value != 'sports') ...[
              SliverToBoxAdapter(
                child: ListenableBuilder(
                  listenable: _sections,
                  builder: (_, _) => !_sections.loaded
                      ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
                      : SectionLanding(
                    key: ValueKey('section_${homeSection.value}'),
                    section: _sections.find(homeSection.value) ?? {'key': homeSection.value, 'kinds': const []},
                    query: _sectionQuery,
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ] else ...[
            SliverToBoxAdapter(child: _buildOpenNow()),
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
                // Matchday cards: next game first, then open games needing players.
                child: Column(
                  children: [
                    PlayersWantedTile(),
                    CrewCard(),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: PlayEntryTile()),
            const SliverToBoxAdapter(child: EventsStrip()),
            SliverToBoxAdapter(child: SportChips()),
            SliverToBoxAdapter(child: _buildDiscovery()),
            _buildVenueList(),
            _buildGhostSection(),
            const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
            ],
          ],
        ),
      )),
    );
  }

  /// Opens a section from For you (or For you from a section), from the top of the page.
  void _openSection(String key) {
    chooseHomeSection(key);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _openNotifications() {
    // Guests have no notifications: send them to sign in instead of an error screen.
    if (!context.read<AuthProvider>().isLoggedIn) {
      context.push('/login');
      return;
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())).then((_) => _loadNotificationCount());
  }

  /// The navy header's height, so pull to refresh starts under it (0 before it is laid out).
  double _headerHeight() {
    final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final b = _headerKey.currentContext?.findRenderObject() as RenderBox?;
        if (mounted && b != null && b.hasSize) setState(() {});
      });
      return 0;
    }
    return box.size.height;
  }

  /// The For you landing (see for_you.dart and the approved "KoCourt new home" design):
  /// a slim light top, the coloured section row, one big banner, then photo rows.
  List<Widget> _forYou() {
    final auth = context.watch<AuthProvider>();
    final first = auth.isLoggedIn ? auth.userName.split(' ').first : '';
    return [
      SliverToBoxAdapter(
        child: ForYouHeader(
          key: _headerKey,
          place: _locating ? tr('Detecting...') : tr(_locationLabel),
          firstName: first,
          fullName: auth.isLoggedIn ? auth.userName : '',
          signedIn: auth.isLoggedIn,
          avatarUrl: auth.avatarUrl,
          unread: _unreadNotifications,
          onPlace: _showLocationPicker,
          onBell: _openNotifications,
          onAvatar: () => context.push('/login'),
        ),
      ),
      SliverToBoxAdapter(
        child: ListenableBuilder(
          listenable: _sections,
          builder: (_, _) => SectionRail(sections: _sections.sections, onOpen: _openSection),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: ListenableBuilder(
            listenable: _sections,
            builder: (_, _) => HeroBanner(sections: _sections.sections, banners: _sections.banners, onOpen: _openSection),
          ),
        ),
      ),
      SliverToBoxAdapter(child: ListenableBuilder(listenable: _sections, builder: (_, _) => _buildPopular())),
      const SliverToBoxAdapter(child: UpcomingStrip()),
      // A weekly habit at a sports place, when its next date is free.
      const SliverToBoxAdapter(child: BookAgainCard()),
      SliverToBoxAdapter(child: ListenableBuilder(listenable: _sections, builder: (_, _) => _buildFreeRow())),
      SliverToBoxAdapter(child: ListenableBuilder(listenable: _sections, builder: (_, _) => _buildOffers())),
      SliverToBoxAdapter(child: ListenableBuilder(listenable: _sections, builder: (_, _) => _buildTrending())),
      SliverToBoxAdapter(child: ListenableBuilder(listenable: _sections, builder: (_, _) => _buildCollections())),
      SliverToBoxAdapter(child: ListenableBuilder(listenable: _sections, builder: (_, _) => _buildTopRated())),
      _buildGhostSection(),
      const SliverToBoxAdapter(child: SizedBox(height: 120)),
    ];
  }

  void _openVenue(Map<String, dynamic> venue, {String? date}) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CourtDetailsScreen(courtId: courtIdFrom(venue['id']), initialDate: date, initialHour: freeHour(venue)),
        ),
      );

  /// Opens a card from /explore/near: a court's page or a place's.
  void _openNear(Map<String, dynamic> item) {
    if (item['page'] == 'court') {
      _openVenue(item);
    } else {
      context.push('/places/${item['id']}');
    }
  }

  String get _placeName => _locationLabel == 'All Venues' ? '' : tr(_locationLabel);

  /// Offers for you: running offers at places near the customer (GET /offers/near).
  Widget _buildOffers() {
    final items = _sections.offers;
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForYouHeading(tr('Offers for you'), sub: tr('Near you · ending soon first'), link: tr('Rewards'), onLink: () => context.push('/rewards')),
        OffersRow(items: items, onOpen: (o) => _openNear(Map<String, dynamic>.from((o['place'] as Map?) ?? const {}))),
      ],
    );
  }

  /// Trending: booked most this week near the customer (GET /explore/home).
  Widget _buildTrending() {
    final items = _sections.trending;
    if (items.isEmpty) return const SizedBox.shrink();
    final place = _placeName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForYouHeading(tr('Trending near you'), sub: place.isEmpty ? tr('Booked most this week') : place),
        TrendingRow(items: items, onOpen: _openNear),
      ],
    );
  }

  /// Collections set by admins, each opening its section; the planning cards until the server answers.
  Widget _buildCollections() {
    final items = _sections.collections;
    if (items.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ForYouHeading(tr('What are you planning?'), sub: tr('Everything for one job, in one place')),
          PlanningRow(onOpen: _openSection),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForYouHeading(tr('Collections')),
        CollectionGrid(items: items, onOpen: (c) => _openSection('${c['section'] ?? 'sports'}')),
      ],
    );
  }

  /// Top rated: a numbered list of the best liked near the customer; Popular until there are reviews.
  Widget _buildTopRated() {
    final items = _sections.topRated;
    if (items.isEmpty) return const SizedBox.shrink();
    final place = _placeName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForYouHeading(tr('Top rated near you'), sub: place.isEmpty ? null : place),
        TopRatedList(items: items, onOpen: _openNear),
      ],
    );
  }

  /// Free right now: courts with a free hour soon, then places and services with room today
  /// (or tomorrow, after closing), from every section.
  Widget _buildFreeRow() {
    final venues = context.watch<VenueProvider>();
    final now = DateTime.now();
    final target = playTarget(PlayTime.now, now);
    var courts = <Map<String, dynamic>>[];
    if (venues.fetched && venues.venues.isNotEmpty) {
      final candidates = venues.venues.where((v) => isOpenNow(v, now)).take(8).toList();
      if (candidates.isNotEmpty) {
        _ensureStrips(target.date, candidates.map((v) => v['id']));
        final loaded = candidates.every((v) => _strips[target.date]?.containsKey('${v['id']}') ?? false);
        if (loaded) {
          courts = withStrips(candidates, _strips[target.date], target, firstHours: _stripFirst[target.date])
              .where((v) => v['free_from'] != null)
              .take(3)
              .toList();
        }
      }
    }
    final cards = <Widget>[
      for (final v in courts)
        FreeNowCard(
          when: freeLabel(v),
          kind: sportLabel(v['type']) == 'Other' || sportLabel(v['type']).isEmpty ? tr('Sports') : tr(sportLabel(v['type'])),
          name: '${v['name'] ?? ''}',
          line: venueListRate(v) != null ? trf('{0} an hour', [rupees(venueListRate(v))]) : '${v['location'] ?? ''}',
          onTap: () => _openVenue(v, date: target.date),
        ),
      for (final p in _sections.freeNow.take(8 - courts.length))
        FreeNowCard(
          when: freeWhenLine(p),
          kind: nearKind(p),
          name: '${p['name'] ?? ''}',
          line: nearPriceLine(p).isNotEmpty ? nearPriceLine(p) : '${p['location'] ?? ''}',
          section: '${p['section'] ?? 'sports'}',
          onTap: () => _openNear(p),
        ),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForYouHeading(tr('Free right now'), link: courts.isNotEmpty ? tr('See all') : null, onLink: courts.isNotEmpty ? () => _openSection('sports') : null),
        SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: cards.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => cards[i],
          ),
        ),
      ],
    );
  }

  /// Popular near you: tall photo cards of the best liked places of every section near the
  /// customer, with an offer ribbon where the place runs one. Until the server answers (or
  /// when it has none), the nearest courts.
  Widget _buildPopular() {
    final venues = context.watch<VenueProvider>();
    final place = _placeName;
    final ribbons = <String, String>{
      for (final o in _sections.offers) '${o['court_id']}': PaymentService.pick(o, 'badge'),
    };
    final cards = <Widget>[
      for (final p in _sections.popular.take(10))
        PopularCard(
          name: '${p['name'] ?? ''}',
          line: [
            if (p['distance_km'] != null) trf('{0} km', [p['distance_km']]),
            if (nearPriceLine(p).isNotEmpty) nearPriceLine(p) else nearKind(p),
          ].join(' · '),
          photo: p['page'] == 'court' ? getVenueImage(p) : photoLink(p['image_url']),
          section: '${p['section'] ?? 'sports'}',
          rating: p['rating'] is num ? p['rating'] as num : num.tryParse('${p['rating'] ?? ''}'),
          reviews: int.tryParse('${p['reviews'] ?? 0}') ?? 0,
          ribbon: ribbons['${p['id']}'],
          onTap: () => _openNear(p),
        ),
      if (_sections.popular.isEmpty)
        for (final v in venues.venues.take(6))
          PopularCard(
            name: '${v['name'] ?? ''}',
            line: [
              if (v['distance_km'] != null) trf('{0} km', [v['distance_km']]),
              if (venueListRate(v) != null) trf('from {0}', [rupees(venueListRate(v))]),
            ].join(' · '),
            photo: getVenueImage(v),
            section: 'sports',
            rating: v['rating'] is num ? v['rating'] as num : num.tryParse('${v['rating'] ?? ''}'),
            ribbon: ribbons['${v['id']}'],
            onTap: () => _openVenue(v),
          ),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ForYouHeading(tr('Popular near you'), sub: place.isEmpty ? null : place),
        SizedBox(
          height: 246,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: cards.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => cards[i],
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    final auth = context.watch<AuthProvider>();
    final brand = context.brand.primary;
    final first = auth.isLoggedIn ? auth.userName.split(' ').first : '';
    return SliverAppBar(
      floating: true,
      snap: true,
      // Room for the greeting alone (two lines in Tamil), so the search sits close under it.
      toolbarHeight: inTamil ? 84 : 66,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      flexibleSpace: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: _showLocationPicker,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Icon(AppIcons.mapPin, size: 13, color: brand),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              _locating ? tr('Detecting...') : tr(_locationLabel),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: AppColors.textSecondary),
                        ],
                      ),
                      const SizedBox(height: 2),
                      // Shrinks a little rather than cutting the greeting when the
                      // header is shared with the Sign in button or a long name.
                      // Tamil runs long: up to two lines at a readable size instead of shrinking.
                      if (inTamil)
                        Text(
                          sectionGreeting(homeSection.value, first),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.display(fontSize: 20, fontWeight: FontWeight.w900, height: 1.15, color: AppColors.playerInk),
                        )
                      else
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            sectionGreeting(homeSection.value, first),
                            maxLines: 1,
                            style: AppFonts.display(fontSize: 26, fontWeight: FontWeight.w900, height: 1.05, color: AppColors.playerInk),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: tr('Open notifications'),
                child: GestureDetector(
                  onTap: () {
                    // Guests have no notifications: send them to sign in instead of an error screen.
                    if (!context.read<AuthProvider>().isLoggedIn) {
                      context.push('/login');
                      return;
                    }
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())).then((_) => _loadNotificationCount());
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.playerBorder),
                        ),
                        child: const Icon(AppIcons.bell, size: 20, color: AppColors.playerInk),
                      ),
                      if (_unreadNotifications > 0)
                        Positioned(
                          top: -2,
                          right: -2,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(color: AppColors.error, shape: BoxShape.circle),
                            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                            child: Text(
                              _unreadNotifications > 9 ? '9+' : '$_unreadNotifications',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // A guest sees a plain Sign in button, not a "?" avatar.
              if (!auth.isLoggedIn)
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: () => context.push('/login'),
                    style: FilledButton.styleFrom(
                      backgroundColor: brand,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                    child: Text(tr('Sign in'), style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                )
              else
              Semantics(
                label: trf('Signed in as {0}', [auth.userName]),
                child: GestureDetector(
                  onTap: auth.isLoggedIn ? null : () => context.push('/login'),
                  child: AppAvatar(
                    name: auth.isLoggedIn ? auth.userName : '',
                    url: auth.isLoggedIn ? auth.avatarUrl : null,
                    size: 44,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "When are you playing?" chips and the swipe stack of venues free at that time.
  Widget _buildOpenNow() {
    final venues = context.watch<VenueProvider>();
    if (!venues.fetched || venues.venues.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final choice = playTimeChoice.value;
    final target = playTarget(choice, now);
    // "Now" starts from venues open now; later times look at every listed venue.
    final candidates = (choice == PlayTime.now ? venues.venues.where((v) => isOpenNow(v, now)) : venues.venues).take(8).toList();
    _ensureStrips(target.date, candidates.map((v) => v['id']));
    final loaded = candidates.every((v) => _strips[target.date]?.containsKey('${v['id']}') ?? false);
    final free = withStrips(candidates, loaded ? _strips[target.date] : null, target, firstHours: _stripFirst[target.date]).take(5).toList();
    final title = switch (choice) {
      PlayTime.now => tr('Free right now'),
      PlayTime.tonight => tr('Free tonight'),
      PlayTime.tomorrowMorning => tr('Free tomorrow morning'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppFonts.display(fontSize: 20)),
          const SizedBox(height: 8),
          const PlayTimeChips(),
          const SizedBox(height: 10),
          if (free.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(loaded ? tr('Nothing free nearby at this time. Try another time.') : tr('Checking free hours…'),
                  style: const TextStyle(color: AppColors.textSecondary)),
            )
          else
            FreeNowStack(
              venues: free,
              date: target.date,
              onOpen: (venue) => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CourtDetailsScreen(
                    courtId: courtIdFrom(venue['id']),
                    initialDate: target.date,
                    initialHour: freeHour(venue),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDiscovery() {
    final venues = context.watch<VenueProvider>();
    Widget chip(String label, String sort) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: venues.sortBy == sort,
          onSelected: (_) {
            if (sort == 'distance' && venues.userLat == null) {
              context.toastError(tr('Turn on location to sort venues that are nearby.'));
            }
            venues.setFilters(sortBy: sort);
          },
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Wrap(
        children: [
          chip(tr('Nearby'), 'distance'),
          chip(tr('Best review'), 'rating'),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(21),
                border: Border.all(color: AppColors.playerBorder),
              ),
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Icon(AppIcons.search, size: 18, color: AppColors.textMuted),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                      decoration: InputDecoration(
                        hintText: tr('Search courts, sports, gyms...'),
                        hintStyle: TextStyle(
                          color: AppColors.textDisabled,
                          fontWeight: FontWeight.w500,
                          fontSize: 13.5,
                        ),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      ),
                      onChanged: (val) {
                        context.read<VenueProvider>().setSearchText(val);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: tr('Open search filters'),
            child: GestureDetector(
            onTap: _showFilterSheet,
            child: Stack(
              children: [
                Container(
                  height: 50,
                  width: 50,
                  decoration: BoxDecoration(
                    color: context.brand.primary,
                    borderRadius: BorderRadius.circular(21),
                  ),
                  child: const Icon(AppIcons.slidersHorizontal, size: 18, color: Colors.white),
                ),
                if (context.watch<VenueProvider>().hasActiveFilters)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 8, height: 8,
                      decoration: const BoxDecoration(color: AppColors.error, shape: BoxShape.circle),
                    ),
                  ),
              ],
            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVenueList() {
    return Consumer<VenueProvider>(
      builder: (context, venues, _) {
        if (venues.isLoading) {
          return SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: List.generate(3, (_) => _buildSkeleton()),
              ),
            ),
          );
        }

        if (venues.venues.isEmpty && venues.fetched) {
          return SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 80),
              child: Column(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.playerSurface,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(AppIcons.map, size: 32, color: AppColors.textDisabled),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    tr('No venues found'),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.playerInk,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('Try a different location or sport'),
                    style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          );
        }

        if (venues.venues.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());

        return SliverMainAxisGroup(
          slivers: [
            // Section header
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Venues near you'),
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                color: AppColors.playerInk,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr('Pick a court and lock in your game'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const DayStripLegend(),
                      ],
                    ),
                    GestureDetector(
                      onTap: () => context.push('/find-courts'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.playerPrimary.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(AppRadius.full),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              tr('View all'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.playerPrimary,
                              ),
                            ),
                            SizedBox(width: 2),
                            Icon(AppIcons.chevronRight, size: 14, color: AppColors.playerPrimary),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Venue cards — lazy built for smooth scrolling
            SliverList.builder(
              itemCount: venues.venues.length,
              itemBuilder: (context, i) {
                final target = playTarget(playTimeChoice.value, DateTime.now());
                if (i == 0) _ensureStrips(target.date, venues.venues.take(8).map((v) => v['id']));
                final raw = venues.venues[i];
                final strip = _strips[target.date]?['${raw['id']}'];
                final first = _stripFirst[target.date]?['${raw['id']}'] ?? 6;
                final hour = nextFreeHour(strip, target.hour, firstHour: first);
                // Matchday: the card shows the day strip and the next free hour for the chosen time.
                final venue = strip == null
                    ? raw
                    : {...raw, 'strip': strip, 'strip_first': first, 'strip_date': target.date, 'strip_hour': target.hour, if (hour != null) 'free_from': '${target.date} ${hour.toString().padLeft(2, '0')}:00:00'};
                return RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: VenueCard(
                      venue: venue,
                      index: i,
                      isFavorited: venues.favorites.contains(venue['id']),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CourtDetailsScreen(
                              courtId: courtIdFrom(venue['id']),
                              initialDate: strip == null ? null : target.date,
                              initialHour: hour,
                            ),
                          ),
                        );
                      },
                      onFavorite: () {
                        final auth = context.read<AuthProvider>();
                        if (!auth.isLoggedIn) {
                          context.push('/login');
                          return;
                        }
                        venues.toggleFavorite(venue['id'], auth.userId!);
                      },
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  /// "Not on KoCourt yet": set apart on grey, never looks bookable, and each
  /// place can still be called, found on a map, or asked to join.
  Widget _buildGhostSection() {
    return Consumer<VenueProvider>(
      builder: (context, venues, _) {
        final all = placesToShow(venues.ghostPlaces, venues.userLat, venues.userLng);
        if (all.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        final shown = all.take(3).toList();
        return SliverToBoxAdapter(
          child: Container(
            margin: const EdgeInsets.only(top: 28),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            color: AppColors.surfaceDim,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Not on KoCourt yet'), style: AppFonts.display(fontSize: 18)),
                const SizedBox(height: 2),
                const Text(
                  "You can't book these here. Call them, or ask them to join so you can book next time.",
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                for (final p in shown) ...[GhostRow(place: p), const SizedBox(height: 10)],
                if (all.length > shown.length)
                  TextButton(
                    onPressed: () => context.push('/not-on-kocourt'),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44), padding: EdgeInsets.zero),
                    child: Text(trf('See all {0} places', [all.length]), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSkeleton() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Shimmer.fromColors(
        baseColor: AppColors.surfaceDim,
        highlightColor: AppColors.playerSurface,
        child: Container(
          height: 240,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
        ),
      ),
    );
  }
}

/// The clock, signal and battery sit on a see-through bar, so the page itself runs
/// up behind them as it scrolls. The icons follow what is under them: white over the
/// dark header, dark once the header has scrolled away and the light page shows.
class StatusBarScrim extends StatefulWidget {
  const StatusBarScrim({
    super.key,
    required this.child,
    this.headerColor,
    this.headerKey,
    this.scroll,
    this.pageColor = AppColors.playerSurface,
  });

  final Widget child;

  /// The colour at the top of this page (its header); null: the page colour.
  final Color? headerColor;

  /// The header, measured to know when it has scrolled out from under the strip.
  final GlobalKey? headerKey;
  final ScrollController? scroll;
  final Color pageColor;

  @override
  State<StatusBarScrim> createState() => _StatusBarScrimState();
}

class _StatusBarScrimState extends State<StatusBarScrim> {
  bool _underHeader = true;

  @override
  void initState() {
    super.initState();
    widget.scroll?.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(StatusBarScrim old) {
    super.didUpdateWidget(old);
    if (old.scroll != widget.scroll) {
      old.scroll?.removeListener(_onScroll);
      widget.scroll?.addListener(_onScroll);
    }
    _onScroll();
  }

  @override
  void dispose() {
    widget.scroll?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final scroll = widget.scroll;
    final box = widget.headerKey?.currentContext?.findRenderObject();
    var under = true;
    if (scroll != null && scroll.hasClients && box is RenderBox && box.hasSize) {
      final top = MediaQuery.paddingOf(context).top;
      under = scroll.offset < box.size.height - top;
    }
    if (under != _underHeader && mounted) setState(() => _underHeader = under);
  }

  @override
  Widget build(BuildContext context) {
    final color = (_underHeader ? widget.headerColor : null) ?? widget.pageColor;
    final dark = ThemeData.estimateBrightnessForColor(color) == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent),
      child: widget.child,
    );
  }
}
