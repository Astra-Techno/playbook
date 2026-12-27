import 'dart:ui';
import 'package:flutter/material.dart';
import '../home/home_logic.dart';
import 'slot_block.dart';
import 'slot_timeline.dart';
import 'addons_sheet.dart';
import 'venue_contact.dart';
import '../places/appointment_logic.dart' show isAppointmentBusiness;
import '../places/visit_logic.dart' show isVisitBusiness;
import '../places/class_logic.dart' show isClassBusiness;
import '../places/places_logic.dart' show isSessionPlace;
import '../subscriptions/subscriptions_screen.dart' show showMemberPass;
import '../bookings/booking_ticket.dart';
import '../reviews/past_booking.dart';
import '../home/widgets/venue_card.dart' show venuePhotoHeroTag;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart';
import '../../core/lang.dart';

int courtIdFrom(dynamic value) {
  if (value is int) return value;
  return int.tryParse('$value') ?? 0;
}

class CourtDetailsScreen extends StatefulWidget {
  final int courtId;
  /// From a "Book 6 AM" button: open on this day (yyyy-MM-dd) with this hour selected if it is free.
  final String? initialDate;
  final int? initialHour;
  const CourtDetailsScreen({super.key, required this.courtId, this.initialDate, this.initialHour});

  @override
  State<CourtDetailsScreen> createState() => _CourtDetailsScreenState();
}

class _CourtDetailsScreenState extends State<CourtDetailsScreen> with SingleTickerProviderStateMixin {
  Map<String, dynamic>? _court;
  List<Map<String, dynamic>> _spaces = [];
  int? _selectedSpaceId;
  bool _loading = true;
  String _selectedDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
  List<Map<String, dynamic>> _slots = [];
  bool _slotsLoading = true;
  String? _slotsError;
  Set<String> _selectedSlots = {};
  int? _pendingHour;
  /// Effective price per hour for the selected day (pricing rules); empty = flat hourly rate.
  Map<int, double> _hourPrices = {};
  int _squad = 4;

  double get _fallbackRate => double.tryParse('${_court?['hourly_rate'] ?? 0}') ?? 0;

  /// The chosen court's own rate when it has one (Court C ₹600), else the venue rate.
  Object? get _headerRate {
    final space = _spaces.firstWhere((s) => courtIdFrom(s['id']) == _selectedSpaceId, orElse: () => const {});
    final own = double.tryParse('${space['hourly_rate'] ?? ''}');
    return own != null && own > 0 ? own : _court?['hourly_rate'];
  }
  bool _bookingLoading = false;
  final _scroll = ScrollController();
  bool _headerCollapsed = false;

  /// The photo is 300 tall; once it is mostly gone the bar shows the venue name.
  void _onScroll() {
    final collapsed = _scroll.hasClients && _scroll.offset > 300 - kToolbarHeight - 48;
    if (collapsed != _headerCollapsed) setState(() => _headerCollapsed = collapsed);
  }
  List<Map<String, dynamic>> _reviews = [];
  List<String> _photos = [];
  double? _avgRating;
  int _reviewCount = 0;
  String? _reviewsError;
  List<Map<String, dynamic>> _plans = [];
  bool _subscribing = false;
  /// The player's membership running here today, and its last day including renewals bought ahead.
  Map<String, dynamic>? _membership;
  String? _memberUntil;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>()..addListener(_onAuthChanged);
    _scroll.addListener(_onScroll);
    _tabController = TabController(length: 3, vsync: this);
    final day = widget.initialDate;
    if (day != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) _selectedDate = day;
    _pendingHour = widget.initialHour;
    _loadCourt();
  }

  @override
  void dispose() {
    _auth?.removeListener(_onAuthChanged);
    _tabController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  AuthProvider? _auth;

  /// What to carry on with once a guest has signed in (book the picked
  /// hours, join a plan). The sign-in screen is closed by then.
  VoidCallback? _afterSignIn;

  void _onAuthChanged() {
    final next = _afterSignIn;
    if (next == null || !(_auth?.isLoggedIn ?? false)) return;
    _afterSignIn = null;
    _whenOnTop(next);
  }

  /// Runs [action] once this page is on top again (the sign-in screen has
  /// closed), checking for up to a few seconds.
  Future<void> _whenOnTop(VoidCallback action) async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        action();
        return;
      }
    }
  }

  /// Opens sign-in with [reason] and carries on with [then] after it.
  Future<void> _signInThen(String reason, VoidCallback then) async {
    _afterSignIn = then;
    final signedIn = await context.push<bool>(Uri(path: '/login', queryParameters: {'return': '1', 'reason': reason}).toString());
    // Closed without signing in: forget the pending step.
    if (signedIn == false && mounted && !(_auth?.isLoggedIn ?? false)) _afterSignIn = null;
  }

  Future<void> _loadCourt() async {
    try {
      final res = await Api().get('/courts/${widget.courtId}');
      final court = Map<String, dynamic>.from(res.data['court'] ?? res.data);
      // A hall, farm house or studio is booked by the session on its own page.
      if (isSessionPlace(court['category']) || isAppointmentBusiness(court['category']) || isVisitBusiness(court['category']) || isClassBusiness(court['category'])) {
        if (mounted) context.replace('/places/${widget.courtId}');
        return;
      }

      List<Map<String, dynamic>> spaces = [];
      try {
        final spRes = await Api().get('/sub-courts', params: {'court_id': widget.courtId});
        spaces = List<Map<String, dynamic>>.from(
          (spRes.data['sub_courts'] ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
      } catch (_) {}

      List<Map<String, dynamic>> reviews = [];
      double? avgRating;
      int reviewCount = 0;
      try {
        final rvRes = await Api().get('/reviews', params: {'court_id': widget.courtId});
        reviews = List<Map<String, dynamic>>.from(
          (rvRes.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
        avgRating = double.tryParse('${rvRes.data['avg_rating'] ?? ''}');
        reviewCount = int.tryParse('${rvRes.data['count'] ?? ''}') ?? reviews.length; // the list stops at 20
        _reviewsError = null;
      } catch (error) {
        _reviewsError = Api.failureMessage(error, fallback: tr('Reviews could not be loaded.'));
        if (_reviewsError == 'court_id required') {
          _reviewsError = tr('Reviews for this venue could not be loaded.');
        }
      }

      // Load photo gallery
      List<String> photos = [];
      try {
        final phRes = await Api().get('/court-photos', params: {'court_id': widget.courtId});
        final photoList = phRes.data['photos'] as List? ?? [];
        photos = photoList.map((p) => p['url']?.toString() ?? '').where((u) => u.isNotEmpty).toList();
      } catch (_) {}

      // Load plans
      List<Map<String, dynamic>> plans = [];
      try {
        final plRes = await Api().get('/plans', params: {'court_id': widget.courtId});
        plans = List<Map<String, dynamic>>.from(
          (plRes.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
        );
      } catch (_) {}

      await _loadMembership();
      if (!mounted) return;
      setState(() {
        _court = court;
        _spaces = spaces;
        _reviews = reviews;
        _photos = photos;
        _avgRating = avgRating;
        _reviewCount = reviewCount;
        _plans = plans;
        _loading = false;
        // Keep the court the player picked when this reloads (after a review, say).
        final kept = spaces.any((s) => courtIdFrom(s['id']) == _selectedSpaceId);
        final spaceId = kept ? _selectedSpaceId! : (spaces.isNotEmpty ? courtIdFrom(spaces.first['id']) : 0);
        _selectedSpaceId = spaceId > 0 ? spaceId : null;
      });

      _loadSlots();
    } catch (e) {
      setState(() {
        _loading = false;
        _slotsLoading = false;
        _slotsError = tr('Slots could not be loaded.');
      });
    }
  }
  int _clockHour(dynamic value, int fallback) {
    final text = '${value ?? ''}'.trim();
    if (text.isEmpty) return fallback;
    final hour = int.tryParse(text.split(':').first);
    if (hour == null || hour < 0 || hour > 23) return fallback;
    return hour;
  }

  Future<void> _loadSlots() async {
    if (mounted) {
      setState(() {
        _slotsLoading = true;
        _slotsError = null;
      });
    }
    var bookings = <Map<String, dynamic>>[];
    final blocked = <String>{};
    try {
      final params = <String, dynamic>{
        'court_id': widget.courtId,
        'date': _selectedDate,
      };
      final spaceId = _selectedSpaceId ?? 0;
      if (spaceId > 0) params['sub_court_id'] = spaceId;

      final res = await Api().get('/bookings', params: params);
      bookings = List<Map<String, dynamic>>.from(
        (res.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
    } catch (error) {
      _slotsError = Api.failureMessage(error, fallback: tr('Slots could not be loaded.'));
    }

    try {
      final bRes = await Api().get('/blocked-slots', params: {
        'court_id': widget.courtId,
        'date': _selectedDate,
        if ((_selectedSpaceId ?? 0) > 0) 'sub_court_id': _selectedSpaceId,
      });
      final bSlots = bRes.data['blocks'] ?? [];
      for (final b in bSlots) {
        final appliesStart = '${b['applies_start'] ?? b['start_time'] ?? ''}';
        final appliesEnd = '${b['applies_end'] ?? b['end_time'] ?? ''}';
        blocked.add('$appliesStart|$appliesEnd');
      }
    } catch (_) {}

    // Same rules checkout uses; on failure the flat hourly rate is shown.
    var hourPrices = <int, double>{};
    try {
      final pRes = await Api().get('/pricing-rules/calculate-day', params: {
        'court_id': widget.courtId,
        'date': _selectedDate,
        if ((_selectedSpaceId ?? 0) > 0) 'sub_court_id': _selectedSpaceId,
      });
      final raw = pRes.data['prices'];
      // PHP sends hours 0–23 as a JSON list (or an object if keys get gaps).
      final Iterable<MapEntry<dynamic, dynamic>> entries =
          raw is Map ? raw.entries : raw is List ? raw.asMap().entries : const [];
      hourPrices = {
        for (final e in entries)
          if (int.tryParse('${e.key}') != null && double.tryParse('${e.value}') != null)
            int.parse('${e.key}'): double.parse('${e.value}'),
      };
    } catch (_) {}

    final slots = <Map<String, dynamic>>[];
    final now = DateTime.now();
    final openHour = _clockHour(_court?['open_time'], 6);
    final closeHour = _clockHour(_court?['close_time'], 22);
    final firstHour = closeHour > openHour ? openHour : 6;
    final lastHour = closeHour > openHour ? closeHour : 22;
    for (int h = firstHour; h < lastHour; h++) {
      final start = '${h.toString().padLeft(2, '0')}:00';
      final end = '${(h + 1).toString().padLeft(2, '0')}:00';
      final key = '$start-$end';
      final slotStart = '$_selectedDate $start:00';
      final slotEnd = '$_selectedDate $end:00';
      final isBooked = bookings.any((b) => intervalsOverlap(
        appliesStart: '${b['start_time'] ?? ''}',
        appliesEnd: '${b['end_time'] ?? ''}',
        slotStart: slotStart,
        slotEnd: slotEnd,
      ));
      final isBlocked = blocked.any((row) {
        final parts = row.split('|');
        if (parts.length != 2) return false;
        return blockCoversSlot(
          appliesStart: parts[0],
          appliesEnd: parts[1],
          slotStart: slotStart,
          slotEnd: slotEnd,
        );
      });
      slots.add({
        'start': start,
        'end': end,
        'key': key,
        'booked': isBooked,
        'blocked': isBlocked,
        'past': slotStartHasPassed(_selectedDate, h, now),
      });
    }

    if (!mounted) return;
    // The hour the player tapped "Book" for, once, if it is still free.
    final wanted = _pendingHour;
    _pendingHour = null;
    final preselect = wanted == null
        ? null
        : slots.where((s) => s['start'] == '${wanted.toString().padLeft(2, '0')}:00' &&
            s['booked'] != true && s['blocked'] != true && s['past'] != true).map((s) => '${s['key']}').firstOrNull;
    setState(() {
      _slots = slots;
      _hourPrices = hourPrices;
      _selectedSlots = {?preselect};
      _slotsLoading = false;
    });
  }

  Future<void> _shareVenue() async {
    final name = _court?['name'] ?? tr('KoCourt Venue');
    final location = _court?['location'] ?? '';
    final rate = _court?['hourly_rate'] ?? '';
    final text = '$name\n${location.isNotEmpty ? '$location\n' : ''}'
        '${rate.toString().isNotEmpty ? '${rupees(rate)}/hr\n' : ''}'
        '\nBook now on KoCourt!\nhttps://www.kocourt.com/courts/${widget.courtId}';
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _book() async {
    final now = DateTime.now();
    setState(() {
      _selectedSlots.removeWhere((key) => slotStartHasPassed(_selectedDate, int.tryParse(key.split(':').first) ?? 0, now));
    });
    if (_selectedSlots.isEmpty) {
      context.toastError(tr('That time has already passed'));
      return;
    }
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) {
      // Sign in, then come straight back here with the same day and hours picked.
      final reason = bookSignInReason('${_court?['name'] ?? ''}', DateTime.tryParse(_selectedDate) ?? now, selectionLabel(_slots, _selectedSlots), now);
      await _signInThen(reason, _book);
      return;
    }

    // Add-ons (bat, balls, bibs) — only asked when the venue rents kit.
    var addonCounts = <int, int>{};
    var addonsRupees = 0;
    try {
      final res = await Api().get('/courts/${widget.courtId}/addons');
      final addons = List<Map<String, dynamic>>.from(
        (res.data['addons'] ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      if (addons.isNotEmpty && mounted) {
        final picked = await AddonsSheet.open(context, addons);
        if (picked == null) return;
        addonCounts = picked;
        addonsRupees = addonsTotal(addons, picked);
      }
    } catch (_) {
      // No add-on list (older server or offline): book the slot without kit.
    }
    if (!mounted) return;

    // Venues that allow it: book now, pay cash or UPI at the desk. Add-ons stay online-only.
    if ('${_court?['pay_at_venue'] ?? 0}' == '1' && addonCounts.isEmpty) {
      final choice = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.bolt_rounded, color: AppColors.playerPrimary),
              title: Text(tr('Pay now')),
              subtitle: Text(tr('UPI or card. Your pass is ready straight away.')),
              onTap: () => Navigator.pop(sheet, 'now'),
            ),
            ListTile(
              leading: const Icon(Icons.storefront_rounded, color: AppColors.secondary),
              title: Text(tr('Pay at the venue')),
              subtitle: Text(tr('Book now, pay cash or UPI at the desk.')),
              onTap: () => Navigator.pop(sheet, 'venue'),
            ),
            const SizedBox(height: 8),
          ]),
        ),
      );
      if (choice == null || !mounted) return;
      if (choice == 'venue') return _bookPayAtVenue();
    }

    setState(() => _bookingLoading = true);

    try {
      // Display estimate only: the server quote re-prices every slot.
      final totalPrice = selectionTotal(_slots, _selectedSlots, _hourPrices, _fallbackRate) + addonsRupees;

      // Build slots array for multi-slot payment
      final slots = _selectedSlots.map((slotKey) {
        final parts = slotKey.split('-');
        final hour = int.tryParse(parts[0].split(':').first) ?? 0;
        return {
          'start_time': '$_selectedDate ${parts[0]}:00',
          'end_time': '$_selectedDate ${parts[1]}:00',
          'total_price': hourPrice(_hourPrices, hour, _fallbackRate),
        };
      }).toList();

      final payload = {
        'court_id': widget.courtId,
        if (_selectedSpaceId != null) 'sub_court_id': _selectedSpaceId,
        'slots': slots,
        if (addonsPayload(addonCounts).isNotEmpty) 'addons': addonsPayload(addonCounts),
        'type': 'hourly',
        'total_price': totalPrice,
      };

      final result = await PaymentService.processPayment(
        context: context,
        amount: totalPrice,
        type: 'booking',
        payload: payload,
        summary: _checkoutSummary(),
      );

      if (!mounted) return;

      if (result.success) {
        HapticFeedback.heavyImpact();
        final bookingIds = bookingIdsFromVerify(result.verifyData);
        if (!mounted) return;
        final skipped = skippedSlotsNotice(result.verifyData);
        if (skipped != null) context.toastInfo(skipped);
        if (bookingIds.isNotEmpty) {
          context.go(confirmationPath(bookingIds.first, _squad));
        } else {
          context.go('/bookings');
        }
      } else if (result.error != 'Payment cancelled') {
        // Closing the review sheet needs no message; a taken slot or failed payment does.
        context.toastError(result.error ?? tr('Payment did not go through. This booking was not confirmed.'));
      }
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: tr('Booking failed. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _bookingLoading = false);
    }
  }

  /// Venue and court, then the day and the chosen hours, joining back-to-back hours into one range.
  List<String> _checkoutSummary() {
    final space = _spaces.firstWhere((s) => int.tryParse('${s['id']}') == _selectedSpaceId, orElse: () => const {});
    final venue = '${_court?['name'] ?? ''}${space.isNotEmpty ? ' · ${space['name']}' : ''}';
    final day = DateTime.tryParse(_selectedDate);
    final hours = _selectedSlots.map((k) => int.tryParse(k.split(':').first) ?? 0).toList()..sort();
    final ranges = <String>[];
    var i = 0;
    while (i < hours.length) {
      var j = i;
      while (j + 1 < hours.length && hours[j + 1] == hours[j] + 1) {
        j++;
      }
      if (day != null) {
        ranges.add(clockRange(DateTime(day.year, day.month, day.day, hours[i]), DateTime(day.year, day.month, day.day, hours[j] + 1)));
      }
      i = j + 1;
    }
    return [
      if (venue.trim().isNotEmpty) venue,
      if (day != null) '${trDay(day)} · ${ranges.join(', ')}',
    ];
  }

  /// One booking per chosen hour, each marked "pay at the venue".
  Future<void> _bookPayAtVenue() async {
    setState(() => _bookingLoading = true);
    final ids = <int>[];
    final failed = <String>[];
    for (final slotKey in _selectedSlots.toList()..sort()) {
      final parts = slotKey.split('-');
      try {
        final res = await Api().post('/bookings', data: {
          'court_id': widget.courtId,
          if (_selectedSpaceId != null) 'sub_court_id': _selectedSpaceId,
          'start_time': '$_selectedDate ${parts[0]}:00',
          'end_time': '$_selectedDate ${parts[1]}:00',
          'type': 'hourly',
          'pay_at_venue': true,
        });
        final id = int.tryParse('${res.data['id']}');
        if (id != null) ids.add(id);
      } catch (error) {
        failed.add('${parts[0]} (${Api.failureMessage(error, fallback: 'not booked')})');
      }
    }
    if (!mounted) return;
    setState(() => _bookingLoading = false);
    if (failed.isNotEmpty) context.toastError(trf('Not booked: {0}', [failed.join(', ')]));
    if (ids.isNotEmpty) {
      HapticFeedback.heavyImpact();
      context.go(confirmationPath(ids.first, _squad));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: AppLoader(),
      );
    }

    if (_court == null) {
      return Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: Center(child: Text(tr('Court not found'))),
      );
    }

    final imageUrl = getVenueImage(_court!);
    final totalPrice = selectionTotal(_slots, _selectedSlots, _hourPrices, _fallbackRate);

    return Scaffold(
      backgroundColor: Colors.white,
      body: CustomScrollView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(),
        slivers: [
          // Hero image
          SliverAppBar(
            expandedHeight: 300,
            pinned: true,
            backgroundColor: AppColors.playerSurface,
            surfaceTintColor: Colors.transparent,
            elevation: _headerCollapsed ? 1 : 0,
            shadowColor: Colors.black26,
            centerTitle: false,
            titleSpacing: 0,
            title: AnimatedOpacity(
              opacity: _headerCollapsed ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Text(
                '${_court!['name'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.display(fontSize: 18, color: AppColors.playerInk),
              ),
            ),
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: Semantics(
                label: tr('Back'),
                button: true,
                child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: ClipOval(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.playerInk, size: 18),
                    ),
                  ),
                ),
              ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Semantics(
                  label: tr('Share venue'),
                  button: true,
                  child: GestureDetector(
                  onTap: _shareVenue,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: ClipOval(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                        child: const Icon(Icons.share_outlined, color: AppColors.playerInk, size: 18),
                      ),
                    ),
                  ),
                ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  // Photo gallery or single image
                  // Receives the photo flying in from the Home venue card.
                  Hero(
                    tag: venuePhotoHeroTag(widget.courtId),
                    child: _photos.length > 1
                        ? PageView.builder(
                            itemCount: _photos.length,
                            itemBuilder: (_, i) => CachedNetworkImage(imageUrl: _photos[i], fit: BoxFit.cover),
                          )
                        : CachedNetworkImage(imageUrl: _photos.isNotEmpty ? _photos.first : imageUrl, fit: BoxFit.cover),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.center,
                        // v5: the photo melts into the page instead of darkening.
                        colors: [AppColors.playerSurface, Color(0x00F6F7FB)],
                      ),
                    ),
                  ),
                  // Photo count badge
                  if (_photos.length > 1)
                    Positioned(
                      top: 60,
                      right: 16,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.photo_library_rounded, size: 13, color: AppColors.playerInk),
                            const SizedBox(width: 5),
                            Text(
                              '${_photos.length} photos',
                              style: const TextStyle(color: AppColors.playerInk, fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Bottom info on image
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 16,
                    child: Row(
                      children: [
                        if (_avgRating != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.secondary,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _avgRating!.toStringAsFixed(1),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                const Icon(Icons.star_rounded, size: 14, color: Colors.white),
                              ],
                            ),
                          ),
                        if (_avgRating != null) const SizedBox(width: 8),
                        if (_reviewCount > 0)
                          Text(
                            _reviewCount == 1 ? tr('1 review') : trf('{0} reviews', [_reviewCount]),
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Court info card
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.playerBorder),
                boxShadow: const [BoxShadow(color: Color(0x14111827), blurRadius: 28, offset: Offset(0, 10))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      (sportLabel(_court!['type']).isEmpty ? const SizedBox.shrink() : StatusTag(tr(sportLabel(_court!['type'])).toUpperCase(), tint: sportTint(_court!['type']))),
                      if (isOpenNow(_court!, DateTime.now()))
                        StatusTag(trf('Open till {0}', [clockLabel(_court!['close_time'] ?? '22:00:00')]), tone: TagTone.free),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          _court!['name'] ?? '',
                          style: AppFonts.display(fontSize: 28, fontWeight: FontWeight.w900, height: 1.05),
                        ),
                      ),
                      if (_court!['is_verified'] == true || _court!['is_verified'] == 1) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.verified_rounded, size: 22, color: AppColors.playerPrimary),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(AppIcons.mapPin, size: 14, color: AppColors.playerPrimary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _court!['location'] ?? '',
                          style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
                        ),
                      ),
                    ],
                  ),
                  // Landmark and one-tap contact: call, WhatsApp, directions
                  VenueContact(court: _court!),
                  if (_court!['hourly_rate'] != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.playerPrimary.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            rupees(_headerRate),
                            style: AppFonts.score(fontSize: 26, color: AppColors.playerPrimary),
                          ),
                          Text(
                            tr('/hr'),
                            style: TextStyle(fontSize: 14, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Spaces selector
          if (_spaces.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Pick a space'), style: AppFonts.display(fontSize: 16)),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 38,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: _spaces.length,
                        itemBuilder: (_, i) {
                          final space = _spaces[i];
                          final selected = _selectedSpaceId == courtIdFrom(space['id']);
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                final nextSpace = courtIdFrom(space['id']);
                                setState(() => _selectedSpaceId = nextSpace > 0 ? nextSpace : null);
                                _loadSlots();
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                decoration: BoxDecoration(
                                  color: selected ? sportTint(_court!['type']).fg : Colors.white,
                                  borderRadius: BorderRadius.circular(AppRadius.full),
                                  border: Border.all(color: selected ? Colors.transparent : AppColors.playerBorder),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  space['name'] ?? trf('Space {0}', [i + 1]),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: selected ? Colors.white : AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Tab bar
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: const Color(0xFFECEEF4),
                borderRadius: BorderRadius.circular(22),
              ),
              padding: const EdgeInsets.all(4),
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [BoxShadow(color: Color(0x1A111827), blurRadius: 3, offset: Offset(0, 1))],
                ),
                labelColor: AppColors.playerInk,
                unselectedLabelColor: AppColors.textSecondary,
                labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                unselectedLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                dividerColor: Colors.transparent,
                splashBorderRadius: BorderRadius.circular(AppRadius.md),
                tabs: [
                  Tab(text: tr('Book')),
                  Tab(text: _reviewCount > 0 ? trf('Reviews · {0}', [_reviewCount]) : tr('Reviews')),
                  Tab(text: _plans.isNotEmpty ? trf('Memberships · {0}', [_plans.length]) : tr('Memberships')),
                ],
              ),
            ),
          ),

          // Tab content
          SliverToBoxAdapter(
            child: AnimatedBuilder(
              animation: _tabController,
              builder: (context, _) {
                if (_tabController.index == 0) {
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        _buildDatePicker(),
                        const SizedBox(height: 16),
                        if (_peakNote != null) _peakBanner(_peakNote!),
                        _buildTimeline(),
                      ],
                    ),
                  );
                }
                if (_tabController.index == 2) {
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: _buildPlans(),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: _buildReviews(),
                );
              },
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 100)),
        ],
      ),

      // Booking bar
      bottomNavigationBar: _selectedSlots.isNotEmpty
          ? Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: 12,
              ),
              margin: EdgeInsets.fromLTRB(12, 0, 12, MediaQuery.of(context).padding.bottom + 12),
              decoration: BoxDecoration(
                color: context.brand.primary,
                borderRadius: BorderRadius.circular(34),
                boxShadow: [
                  BoxShadow(
                    color: context.brand.primary.withValues(alpha: 0.35),
                    blurRadius: 30,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: Row(
                children: [
                  // Price summary
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          selectionLabel(_slots, _selectedSlots),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFE5DAFF),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          rupees(totalPrice),
                          style: AppFonts.score(fontSize: 26, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  // Book button
                  Flexible(
                    child: SizedBox(
                      height: 54,
                      child: ElevatedButton(
                        onPressed: _bookingLoading ? null : _book,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: AppColors.playerPrimary,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: const StadiumBorder(),
                          elevation: 0,
                          shadowColor: AppColors.playerPrimary.withValues(alpha: 0.3),
                        ),
                      child: _bookingLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: AppSpinner(),
                            )
                          : FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                tr('Continue to pay'),
                                maxLines: 1,
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.playerPrimary),
                              ),
                            ),
                    ),
                  ),
                ),
                ],
              ),
            )
          : null,
    );
  }

  Widget _buildDatePicker() {
    final today = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('Pick a day'), style: AppFonts.display(fontSize: 16)),
        const SizedBox(height: 10),
        SizedBox(
          height: 80,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: 14,
            itemBuilder: (_, i) {
              final date = today.add(Duration(days: i));
              final dateStr = DateFormat('yyyy-MM-dd').format(date);
              final selected = _selectedDate == dateStr;
              final isToday = i == 0;

              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedDate = dateStr);
                  _loadSlots();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  width: 56,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    color: selected ? AppColors.playerPrimary : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: selected ? null : Border.all(color: AppColors.borderLight),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: AppColors.playerPrimary.withValues(alpha: 0.3),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.03),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        isToday ? tr('TODAY') : trWeekday(date).toUpperCase(),
                        style: TextStyle(
                          fontSize: isToday ? 8 : 9,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white.withValues(alpha: 0.7) : AppColors.textMuted,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${date.day}',
                        style: AppFonts.score(fontSize: 22, color: selected ? Colors.white : AppColors.playerInk),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        trMonth(date).toUpperCase(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white.withValues(alpha: 0.7) : AppColors.textMuted,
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
        ),
      ],
    );
  }

  Widget _peakBanner(String note) {
    final member = note.startsWith('Your membership');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: member ? const Color(0xFFE7F8F0) : AppColors.warningLight, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(member ? Icons.verified_rounded : Icons.bolt_rounded, size: 18, color: member ? const Color(0xFF04603F) : AppColors.warningDark),
        const SizedBox(width: 8),
        Expanded(child: Text(note, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: member ? const Color(0xFF04603F) : AppColors.warningDark))),
        if (!member && _plans.isNotEmpty)
          TextButton(onPressed: () => _tabController.animateTo(2), child: Text(tr('Plans'))),
      ]),
    );
  }

  Widget _buildTimeline() {
    if (_slotsLoading && _slots.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: AppLoader(),
      );
    }
    if (_slots.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          children: [
            Text(_slotsError ?? tr('No slots for this day.'), textAlign: TextAlign.center),
            TextButton(onPressed: _loadSlots, child: Text(tr('Try again'))),
          ],
        ),
      );
    }

    return Column(
      children: [
        SlotTimeline(
          slots: _slots,
          selected: _selectedSlots,
          prices: _hourPrices,
          fallbackRate: _fallbackRate,
          onChanged: (next) => setState(() => _selectedSlots = next),
          onTakenTap: _suggestNextOpenSlot,
        ),
        if (_selectedSlots.isNotEmpty)
          SquadSplit(
            total: selectionTotal(_slots, _selectedSlots, _hourPrices, _fallbackRate),
            players: _squad,
            onPlayers: (n) => setState(() => _squad = n),
          ),
      ],
    );
  }

  Future<void> _loadMembership() async {
    if (!context.read<AuthProvider>().isLoggedIn) return;
    try {
      final res = await Api().get('/subscriptions', params: {'court_id': widget.courtId});
      final active = res.data['active'];
      _membership = active is Map ? Map<String, dynamic>.from(active) : null;
      _memberUntil = res.data['until']?.toString() ?? _membership?['end_date']?.toString();
    } catch (_) {
      // Keep what we had; the venue page still works without it.
    }
  }

  /// Members-only peak hours for the chosen space (a space can override the venue), with the player's cover.
  String? get _peakNote {
    final court = _court;
    if (court == null) return null;
    final space = _spaces.where((s) => courtIdFrom(s['id']) == _selectedSpaceId).firstOrNull;
    final override = space?['peak_members_override'];
    final membersOnly = override == null || '$override'.isEmpty ? '${court['peak_members_only']}' == '1' || court['peak_members_only'] == true : '$override' == '1';
    return peakAccessNote(
      membersOnly: membersOnly,
      morning: clockRange(court['morning_peak_start'] ?? '05:00:00', court['morning_peak_end'] ?? '09:00:00'),
      evening: clockRange(court['evening_peak_start'] ?? '17:00:00', court['evening_peak_end'] ?? '21:00:00'),
      memberSlotType: _membership?['slot_type'],
    );
  }

  Widget _memberCard() {
    final m = _membership!;
    final until = DateTime.tryParse('${_memberUntil ?? m['end_date'] ?? ''}');
    final paused = frozenUntil(m['frozen_from'], m['frozen_until']);
    final access = '${m['slot_type'] ?? 'full_day'}' == 'morning'
        ? tr('Morning peak')
        : '${m['slot_type']}' == 'evening'
            ? tr('Evening peak')
            : '${m['slot_type']}' == 'unlimited'
                ? tr('All peak hours')
                : tr('All day');
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: KoCard(
        sport: _court?['type'],
        kicker: "You're a member",
        title: '${m['plan_name'] ?? 'Membership'}',
        meta: paused != null ? trf('Paused until {0}', [DateFormat('d MMM').format(paused)]) : null,
        stats: [
          if (until != null) KoStat(DateFormat('d MMM').format(until), 'until'),
          KoStat(access, tr('member hours')),
        ],
        actionLabel: tr('Show my pass'),
        onAction: () => showMemberPass(context, {...m, 'court_name': _court?['name'] ?? ''}),
      ),
    );
  }

  Future<void> _subscribeToPlan(Map<String, dynamic> plan) async {
    final auth = context.read<AuthProvider>();
    if (!auth.isLoggedIn) {
      await _signInThen(trf('Sign in to join {0}.', [plan['name'] ?? 'this plan']), () => _subscribeToPlan(plan));
      return;
    }

    setState(() => _subscribing = true);
    try {
      final price = double.tryParse('${plan['price'] ?? 0}') ?? 0;

      final payload = {
        'plan_id': plan['id'],
        'court_id': widget.courtId,
        'slot_type': plan['slot_type'] ?? 'full_day',
        'duration_days': plan['duration_days'] ?? 30,
      };

      final result = await PaymentService.processPayment(
        context: context,
        amount: price,
        type: 'subscription',
        payload: payload,
        summary: [
          '${plan['name'] ?? 'Membership'} · ${_court?['name'] ?? ''}',
          trf('{0} days from today', [plan['duration_days'] ?? 30]),
        ],
      );

      if (!mounted) return;

      if (result.success) {
        HapticFeedback.heavyImpact();
        final extending = '${_membership?['plan_id']}' == '${plan['id']}';
        context.toastSuccess(extending ? tr('Membership extended.') : tr('Membership active. Enjoy your games!'));
        await _loadMembership();
        if (mounted) setState(() {});
      } else {
        context.toastError(result.error ?? tr('Subscription failed'));
      }
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: tr('Payment did not go through. You were not charged.')));
      }
    } finally {
      if (mounted) setState(() => _subscribing = false);
    }
  }

  void _suggestNextOpenSlot(int fromIndex) {
    for (var i = fromIndex + 1; i < _slots.length; i++) {
      final slot = _slots[i];
      final hour = int.tryParse('${slot['start']}'.split(':').first) ?? 0;
      final past = slotStartHasPassed(_selectedDate, hour, DateTime.now());
      if (slot['booked'] == true || slot['blocked'] == true || past) continue;
      final key = '${slot['key']}';
      final label = '${slot['start'] ?? key}';
      context.toastInfo(trf('Next free slot is {0}', [label]), actionLabel: tr('Select'), onAction: () {
        if (mounted) setState(() => _selectedSlots.add(key));
      });
      return;
    }
    context.toastInfo(tr('No later slot is free today. Try another date.'));
  }

  Widget _buildPlans() {
    final plans = _plans.where((plan) => '${plan['is_active'] ?? 1}' != '0').toList();
    if (plans.isEmpty && _membership != null) return _memberCard();
    if (plans.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(
            children: [
              Icon(Icons.card_membership_rounded, size: 40, color: AppColors.textDisabled),
              const SizedBox(height: 12),
              Text(tr('No plans available'), style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_membership != null) _memberCard(),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            tr('A membership lets you book the hours kept for members and gives you a door pass. Each game you book is still paid for.'),
            style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textSecondary),
          ),
        ),
        ...plans.map((plan) {
        final price = double.tryParse('${plan['price'] ?? 0}') ?? 0;
        final days = int.tryParse('${plan['duration_days'] ?? 30}') ?? 30;
        final access = switch ('${plan['slot_type'] ?? 'full_day'}') {
          'morning' => tr('Morning peak'),
          'evening' => tr('Evening peak'),
          'unlimited' => tr('All peak hours'),
          _ => tr('All day'),
        };
        // What the owner wrote: the description, else the benefits (either can be saved empty).
        final description = '${plan['description'] ?? ''}'.trim();
        final about = description.isNotEmpty ? description : '${plan['benefits'] ?? ''}'.trim();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: KoCard(
            sport: _court?['type'],
            kicker: tr('Membership'),
            title: '${plan['name'] ?? 'Plan'}',
            meta: about.isEmpty ? null : about,
            badge: rupees(price),
            stats: [
              KoStat('$days', 'days'),
              KoStat(access, tr('member hours')),
              if (price > 0 && days > 0) KoStat(rupees((price / days).ceil()), tr('per day')),
            ],
            actionLabel: _subscribing
                ? tr('Processing…')
                : '${'${_membership?['plan_id']}' == '${plan['id']}' ? 'Extend' : 'Join'} · ${rupees(price)}',
            onAction: _subscribing ? null : () => _subscribeToPlan(plan),
          ),
        );
      }),
      ],
    );
  }

  void _writeReview() async {
    final auth = context.read<AuthProvider>();
    final userId = auth.userId;
    if (!auth.isLoggedIn || userId == null) {
      context.push('/login');
      return;
    }
    // One review per venue (the server refuses a second): open the player's own one to edit.
    final mine = _myReview(userId);
    if (mine != null) {
      final saved = await ReviewSheet.show(context, courtId: widget.courtId, userId: userId, courtName: _court?['name'], existing: mine);
      if (saved == true) _loadCourt();
      return;
    }
    int? bookingId;
    try {
      final res = await Api().get('/bookings', params: {'user_id': userId});
      final records = res.data is Map ? res.data['records'] : null;
      if (records is List) {
        bookingId = pastBookingId(records, widget.courtId, DateTime.now());
      }
    } catch (_) {}
    if (!mounted) return;
    final result = await ReviewSheet.show(
      context,
      courtId: widget.courtId,
      userId: userId,
      courtName: _court?['name'],
      bookingId: bookingId,
    );
    if (result == true) _loadCourt();
  }

  Map<String, dynamic>? _myReview(int? userId) =>
      userId == null ? null : _reviews.where((r) => '${r['user_id']}' == '$userId').firstOrNull;

  Widget _buildReviews() {
    final hasMine = _myReview(context.watch<AuthProvider>().userId) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton.icon(
            onPressed: _writeReview,
            icon: const Icon(Icons.rate_review_outlined, size: 16),
            label: Text(hasMine ? tr('Edit your review') : tr('Write a review')),
          ),
        ),
        const SizedBox(height: 16),
        if (_reviewsError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_reviewsError!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
          ),
        if (_reviews.isEmpty && _reviewsError == null)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(tr('No reviews yet'), style: TextStyle(color: AppColors.textMuted)),
            ),
          ),
        ..._buildReviewCards(),
      ],
    );
  }

  List<Widget> _buildReviewCards() {
    if (_reviews.isEmpty) return [];

    return _reviews.map((r) {
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.playerSurface,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: AppColors.surfaceMuted,
                    child: Text(
                      '${r['user_name'] ?? ''}'.isEmpty ? '?' : '${r['user_name']}'[0].toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(TextSpan(children: [
                          TextSpan(text: '${r['user_name'] ?? 'Player'}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          if (timeAgo(r['created_at']).isNotEmpty)
                            TextSpan(text: '  ·  ${timeAgo(r['created_at'])}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                        ])),
                        Row(
                          children: List.generate(5, (i) => Padding(
                            padding: const EdgeInsets.only(right: 2),
                            child: Icon(
                              Icons.star_rounded,
                              size: 14,
                              color: i < (int.tryParse('${r['rating'] ?? 0}') ?? 0) ? const Color(0xFFF59E0B) : AppColors.textDisabled,
                            ),
                          )),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (r['comment'] != null && r['comment'].toString().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  plainText(r['comment']),
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.5),
                ),
              ],
              // The venue's answer, written in the owner app.
              if ('${r['owner_reply'] ?? ''}'.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.sm)),
                  child: Text(trf('Venue reply: {0}', [plainText(r['owner_reply'])]), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4)),
                ),
              ],
            ],
          ),
        );
    }).toList();
  }
}
