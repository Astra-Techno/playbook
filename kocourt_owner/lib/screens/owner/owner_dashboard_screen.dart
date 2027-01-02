import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner_copy.dart';
import 'dashboard_load.dart';
import 'venue_access.dart';
import 'venue_listing.dart' show venueTakingBookings;
import 'venue_detail_screen.dart';
import 'edit_venue_screen.dart';
import 'earnings_figures.dart';
import 'occupancy_figures.dart';
import '../../widgets/sheets/claim_venue_sheet.dart';
import '../onboarding/onboarding_case_screen.dart';
import '../onboarding/onboarding_cases_screen.dart';
import '../onboarding/onboarding_fields.dart';

class OwnerDashboardScreen extends StatefulWidget {
  const OwnerDashboardScreen({super.key});

  @override
  State<OwnerDashboardScreen> createState() => _OwnerDashboardScreenState();
}

class _OwnerDashboardScreenState extends State<OwnerDashboardScreen> {
  List<Map<String, dynamic>> _owned = [];
  List<Map<String, dynamic>> _assigned = [];
  List<Map<String, dynamic>> _ghostPlaces = [];
  bool _loading = true;
  String? _ownedError;
  String? _staffError;
  DayCollected? _collected;
  String? _collectedError;
  Map<int, TodayOccupancy> _occupancy = {};
  String? _occupancyError;

  /// Venue setups waiting for this person's confirm, and whether they set venues up for KoCourt.
  List<SetupCase> _waiting = [];
  bool _isExecutive = false;

  List<VenueListing> get _listings => mergeVenueListings(owned: _owned, assigned: _assigned);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, dynamic> _courtMap(dynamic raw) {
    final map = Map<String, dynamic>.from(raw as Map);
    map.remove('owner_phone');
    return map;
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final venues = context.read<VenueProvider>();
    final ownerId = auth.userId;
    // The bell's count: past notifications, the same list as the notifications screen.
    if (ownerId != null) context.read<NotificationsProvider>().fetch(ownerId);
    if (ownerId == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _ownedError = ot('Please sign in again.');
        _staffError = ot('Please sign in again.');
      });
      return;
    }
    final together = await loadTogether(
      owned: () async {
        try {
          final res = await Api().get('/courts', params: {'owner_id': ownerId});
          return (
            rows: List<Map<String, dynamic>>.from((res.data['records'] ?? []).map(_courtMap)),
            error: null as String?,
          );
        } catch (error) {
          return (rows: null as List<Map<String, dynamic>>?, error: Api.failureMessage(error, fallback: ot('Couldn’t load your venues.')));
        }
      }(),
      staff: () async {
        try {
          final res = await Api().get('/court-staff/my-courts');
          return (
            rows: List<Map<String, dynamic>>.from((res.data['courts'] ?? []).map(_courtMap)),
            error: null as String?,
          );
        } catch (error) {
          return (rows: null as List<Map<String, dynamic>>?, error: Api.failureMessage(error, fallback: 'Couldn’t load venues assigned to you.'));
        }
      }(),
      ghosts: () async {
        try {
          if (!await _placeForClaims(venues)) return null;
          await venues.fetchGhostPlaces(userId: ownerId);
          return venues.ghostPlaces;
        } catch (_) {
          return null;
        }
      }(),
    );
    final owned = together.owned.rows;
    final ownedError = together.owned.error;
    final assigned = together.staff.rows;
    final staffError = together.staff.error;
    if (together.ghosts != null) _ghostPlaces = together.ghosts!;

    var waiting = _waiting;
    var isExecutive = _isExecutive;
    try {
      final res = await Api().get('/onboarding/me');
      final me = asMap(res.data);
      waiting = asMapList(me['waiting']).map(SetupCase.fromJson).toList();
      isExecutive = me['is_executive'] == true;
    } catch (_) {
      // Onboarding is optional on this screen; the venues still load.
    }

    DayCollected? collected;
    String? collectedError;
    final showCollections = owned != null && owned.isNotEmpty;
    if (showCollections) {
      try {
        final res = await Api().get('/earnings', params: {'owner_id': ownerId});
        final raw = res.data is Map ? res.data['summary'] : null;
        if (raw is! Map) {
          throw const FormatException('Collections response was incomplete.');
        }
        collected = dayCollected(Map<String, dynamic>.from(raw));
        if (collected == null) {
          throw const FormatException('Collections response was incomplete.');
        }
      } catch (error) {
        collectedError = error is FormatException
            ? error.message
            : Api.failureMessage(error, fallback: 'Couldn’t load today’s collections.');
      }
    }

    Map<int, TodayOccupancy>? occupancy;
    String? occupancyError;
    final hasVenue = (owned != null ? owned.isNotEmpty : _owned.isNotEmpty) ||
        (assigned != null ? assigned.isNotEmpty : _assigned.isNotEmpty);
    if (hasVenue && auth.userId != null) {
      try {
        final res = await Api().get('/courts/occupancy');
        occupancy = occupancyByVenue(res.data);
      } catch (error) {
        occupancyError = Api.failureMessage(error, fallback: 'Couldn’t load today’s bookings.');
      }
    }

    if (!mounted) return;
    setState(() {
      _waiting = waiting;
      _isExecutive = isExecutive;
      if (owned != null) _owned = owned;
      if (assigned != null) _assigned = assigned;
      _ownedError = ownedError;
      _staffError = staffError;
      if (showCollections && collected != null) {
        _collected = collected;
        _collectedError = null;
      } else if (showCollections) {
        _collectedError = collectedError;
      } else if (owned != null) {
        _collected = null;
        _collectedError = null;
      }
      if (hasVenue && occupancy != null) {
        _occupancy = occupancy;
        _occupancyError = null;
      } else if (hasVenue) {
        _occupancyError = occupancyError;
      } else if (owned != null && assigned != null) {
        _occupancy = {};
        _occupancyError = null;
      }
      _loading = false;
    });
  }

  /// Unclaimed venues are found around a point: the phone's location, else the owner's first venue.
  /// The owner app never set one before, so "Claim your venue" could not appear.
  Future<bool> _placeForClaims(VenueProvider venues) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await askInTurn(Geolocator.requestPermission);
      if (permission == LocationPermission.whileInUse || permission == LocationPermission.always) {
        final here = await Geolocator.getLastKnownPosition() ??
            await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 6)),
            );
        venues.setLocation(here.latitude, here.longitude);
        return true;
      }
    } catch (_) {
      // No location service: fall back to a venue the owner already has.
    }
    for (final v in _owned) {
      final lat = double.tryParse('${v['lat'] ?? ''}');
      final lng = double.tryParse('${v['lng'] ?? ''}');
      if (lat != null && lng != null) {
        venues.setLocation(lat, lng);
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      // The deep purple header of the approved design, as in the customer app.
      appBar: AppBar(
        backgroundColor: context.brand.primaryDark,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        toolbarHeight: 64,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
        title: Text(ot('My venues'), style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white)),
        actions: [
          // Past notifications, with the number not read yet (before, only under Profile).
          Builder(builder: (context) {
            final unread = context.watch<NotificationsProvider>().unreadCount;
            return IconButton(
              tooltip: ownerPhrase(ownerLanguage.value, 'notifications'),
              onPressed: () async {
                final bell = context.read<NotificationsProvider>();
                final userId = context.read<AuthProvider>().userId;
                await context.push('/notifications');
                if (userId != null) bell.fetch(userId);
              },
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text(unread > 99 ? '99+' : '$unread'),
                backgroundColor: AppColors.amber,
                textColor: AppColors.primary,
                child: const Icon(Icons.notifications_outlined, color: Colors.white),
              ),
            );
          }),
          TextButton.icon(
            onPressed: () => context.push('/scan'),
            icon: const Icon(Icons.qr_code_scanner_rounded, color: Colors.white),
            label: Text(ot('Check in'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
          GestureDetector(
            onTap: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => const EditVenueScreen(),
            )).then((_) => _load()),
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.plus, size: 14, color: context.brand.primary),
                  SizedBox(width: 4),
                  Text(ot('Add'), style: TextStyle(color: context.brand.primary, fontWeight: FontWeight.w700, fontSize: 13)),
                ],
              ),
            ),
          ),
        ],
      ),
      body: _loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.primary,
              child: _venueList(),
            ),
    );
  }

  Widget _venueList() {
    final listings = _listings;
    final owned = listings.where((venue) => venue.isOwner).toList();
    final assigned = listings.where((venue) => !venue.isOwner).toList();
    final loadFailed = _ownedError != null || _staffError != null;
    final showEmpty = listings.isEmpty && _ghostPlaces.isEmpty && !loadFailed && _waiting.isEmpty && !_isExecutive;

    if (showEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Center(
            child: Column(
              children: [
                Icon(AppIcons.layoutGrid, size: 48, color: AppColors.textDisabled),
                const SizedBox(height: 16),
                Text(ot('No venues yet'), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => const EditVenueScreen(),
                  )).then((_) => _load()),
                  icon: const Icon(AppIcons.plus, size: 16),
                  label: Text(ot('Add your first business')),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        if (loadFailed) ...[
          _loadErrorCard(),
          const SizedBox(height: 16),
        ],
        for (final c in _waiting) ...[
          KoCard(
            kicker: ot('Your venue setup is ready to check'),
            title: c.venueName.isEmpty ? ot('Your venue') : c.venueName,
            meta: ot('One summary and one button. Takes two minutes.'),
            actionLabel: ot('Check it'),
            onAction: () => _openSetup(c.id),
            onTap: () => _openSetup(c.id),
          ),
          const SizedBox(height: 16),
        ],
        if (_isExecutive) ...[
          KoCard(
            kicker: ot('For the KoCourt team'),
            title: ot('Venue setups'),
            meta: ot('Set up a venue with the owner beside you'),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OnboardingCasesScreen())).then((_) => _load()),
          ),
          const SizedBox(height: 16),
        ],
        if (listings.isNotEmpty) ...[
          _todayCard(owned.length, assigned.length),
          for (final error in [?_collectedError, ?_occupancyError]) ...[
            const SizedBox(height: 8),
            Text(error, style: const TextStyle(color: AppColors.error, fontSize: 13)),
          ],
          const SizedBox(height: 18),
        ],
        if (owned.isNotEmpty) ...[
          Text(ot('Your venues'), style: AppFonts.display(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          ...owned.map(_venueCard),
        ],
        if (assigned.isNotEmpty) ...[
          if (owned.isNotEmpty) const SizedBox(height: 12),
          Text(ot('Assigned to you'), style: AppFonts.display(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          ...assigned.map(_venueCard),
        ],
        if (_ghostPlaces.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(ot('Claim your venue'), style: AppFonts.display(fontSize: 18)),
          const SizedBox(height: 4),
          Text(
            ot('Nearby venues not yet on KoCourt'),
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          ..._ghostPlaces.map((place) => _ghostPlaceCard(place)),
        ],
      ],
    );
  }

  Future<void> _openSetup(int id) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => OnboardingCaseScreen(caseId: id)));
    if (mounted) _load();
  }

  Widget _loadErrorCard() {
    final messages = <String>[
      ?_ownedError,
      ?_staffError,
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEECEC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Couldn’t refresh venues',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 6),
          Text(messages.join('\n'), style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4)),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _loading ? null : () {
              setState(() => _loading = true);
              _load();
            },
            child: Text(ot('Try again')),
          ),
        ],
      ),
    );
  }

  /// Today at a glance, in the purple of the header: money collected, then three numbers.
  Widget _todayCard(int ownedCount, int assignedCount) {
    final total = ownedCount + assignedCount;
    final collected = _collected;
    final bookings = _occupancy.values.fold<int>(0, (sum, day) => sum + day.confirmedCount);
    final title = collected != null
        ? otf('{0} collected', [rupees(collected.allToday)])
        : (bookings == 1 ? ot('1 booking today') : otf('{0} bookings today', [bookings]));
    final meta = assignedCount > 0
        ? otf('{0} owned · {1} assigned', [ownedCount, assignedCount])
        : collected != null
            ? (collected.deskToday > 0
                ? otf('{0} online · {1} at the desk', [rupees(collected.today), rupees(collected.deskToday)])
                : ot('Paid bookings at venues you own, after refunds'))
            : ot('Venues the owner has shared with you');
    final stats = [
      if (collected != null) (rupees(collected.allWeek), ot('This week')),
      ('$bookings', ot('Bookings', variant: 'stat')),
      ('${_listings.where((v) => venueTakingBookings(v.court)).length}/$total', ot('Taking bookings')),
    ];
    return Semantics(
      container: true,
      label: [ot('Today'), title, meta, for (final s in stats) '${s.$1} ${s.$2}'].join(', '),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(gradient: context.brand.gradient, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ot('Today').toUpperCase(),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1, color: Color(0xCCFFFFFF))),
            const SizedBox(height: 2),
            Text(title, style: AppFonts.display(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white)),
            Text(meta, style: const TextStyle(fontSize: 13, color: Color(0xD9FFFFFF))),
            const SizedBox(height: 14),
            Row(
              children: [
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // A big week (₹1,76,300) shrinks to fit rather than being cut off.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(stats[i].$1, maxLines: 1, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Colors.white)),
                          ),
                          Text(stats[i].$2,
                              maxLines: 2,
                              style: const TextStyle(fontSize: 11.5, height: 1.2, color: Color(0xD9FFFFFF))),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _venueCard(VenueListing venue) {
    final c = venue.court;
    final courtId = venue.id;
    final day = courtId == null ? null : _occupancy[courtId];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KoCard(
        sport: c['type'],
        kicker: c['is_public'] == false
            ? otf('Private · {0}', [ot(venue.accessLabel)])
            : venueTakingBookings(c)
                ? ot(venue.accessLabel)
                : otf('Not taking bookings · {0}', [ot(venue.accessLabel)]),
        title: '${c['name'] ?? ''}',
        meta: '${c['location'] ?? ''}',
        stats: [
          if (day != null) KoStat('${day.confirmedCount}', ot('Bookings today')),
          if (day != null && day.openMinutes > 0)
            KoStat('${(day.bookedMinutes * 100 / day.openMinutes).round()}%', ot('Booked today')),
        ],
        onTap: courtId == null
            ? null
            : () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => VenueDetailScreen(courtId: courtId, openedAsOwner: venue.isOwner, staffRole: venue.staffRole),
                )).then((_) => _load()),
      ),
    );
  }

  Widget _ghostPlaceCard(Map<String, dynamic> place) {
    final rawImg = place['image_url'];
    final imageUrl = (rawImg is String && rawImg.isNotEmpty) ? rawImg : venueImages['other']!;
    final requestCount = place['request_count'] ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(16), bottomLeft: Radius.circular(16)),
            child: ColorFiltered(
              colorFilter: const ColorFilter.matrix([
                0.6, 0.2, 0.1, 0, 20,
                0.2, 0.6, 0.1, 0, 20,
                0.2, 0.2, 0.5, 0, 20,
                0, 0, 0, 1, 0,
              ]),
              child: Image.network(imageUrl, width: 100, height: 88, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(place['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  const SizedBox(height: 3),
                  Text(
                    place['address'] ?? '',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (requestCount > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      '$requestCount interested',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: SizedBox(
              height: 32,
              child: ElevatedButton(
                onPressed: () {
                  final auth = context.read<AuthProvider>();
                  final uid = auth.userId;
                  if (uid == null) return;
                  ClaimVenueSheet.show(context, place, uid).then((claimed) {
                    if (claimed == true) _load();
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  elevation: 0,
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                child: Text(ot('Claim')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
