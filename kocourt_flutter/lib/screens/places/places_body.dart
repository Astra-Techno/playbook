import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'appointment_logic.dart';
import 'visit_logic.dart';
import 'class_logic.dart';
import 'places_logic.dart';
import 'service_view.dart' show serviceIcon;
import '../../core/lang.dart';
import '../home/sections_logic.dart' show freeWhenLine, ratingLine, sectionSorts, sectionSortLabel;

/// Halls, farm houses and studios near the player, for Home's "Halls" side: the kind of
/// place, a date it must be free on, guests, quick filters, then the places.
class PlacesBody extends StatefulWidget {
  /// [services]: wedding and event services instead of places; [kinds]: only these kinds
  /// (those with businesses near the customer), in this order.
  const PlacesBody({super.key, this.services = false, this.kinds, this.query = ''});
  final bool services;
  final List<String>? kinds;

  /// The section's search: only places whose name or area holds it.
  final String query;

  @override
  State<PlacesBody> createState() => _PlacesBodyState();
}

class _PlacesBodyState extends State<PlacesBody> {
  List<Map<String, dynamic>> _kinds = const [];
  List<Map<String, dynamic>> _serviceKinds = const [];
  List<Map<String, dynamic>> _appointmentKinds = const [];
  List<Map<String, dynamic>> _visitKinds = const [];
  List<Map<String, dynamic>> _classKinds = const [];
  String _kind = 'hall';

  bool get _services => widget.services;
  DateTime? _date;
  int? _guests;
  final Map<String, String> _filters = {};
  List<Map<String, dynamic>> _places = const [];
  String _sort = 'nearby';
  bool _loading = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _kind = widget.kinds?.firstOrNull ?? (_services ? serviceKinds.first : 'hall');
    _loadKinds();
    _load();
  }

  Future<void> _loadKinds() async {
    try {
      final res = await Api().get('/places/categories');
      if (mounted) {
        setState(() {
          _kinds = placeKinds(res.data);
          _serviceKinds = serviceKindsOf(res.data);
          _appointmentKinds = appointmentKindsOf(res.data);
          _visitKinds = visitKindsOf(res.data);
          _classKinds = classKindsOf(res.data);
        });
      }
    } catch (_) {
      // The tabs fall back to the three known kinds; filters just don't show.
    }
  }

  Map<String, dynamic>? get _kindInfo => [..._kinds, ..._serviceKinds, ..._appointmentKinds, ..._visitKinds, ..._classKinds].where((k) => k['key'] == _kind).firstOrNull;

  /// Salons, garages and the like, booked by time: a list of businesses open on a day. Home
  /// services too, booked by arrival window: only those that travel to the customer are listed.
  bool get _appointments => isAppointmentBusiness(_kind) || isVisitBusiness(_kind);
  bool get _visits => isVisitBusiness(_kind);

  /// Tuition, music, dance: batches meeting on set days. The day filter finds batches meeting that weekday.
  bool get _classes => isClassBusiness(_kind);

  String _tab(String key) =>
      _services ? _serviceTab(key) : kindTab(key);

  String _serviceTab(String key) {
    final kind = [..._serviceKinds, ..._appointmentKinds, ..._visitKinds, ..._classKinds].where((k) => k['key'] == key).firstOrNull;
    return kind?['label'] != null ? trLabel(kind) : appointmentTab(key);
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    final venues = context.read<VenueProvider>();
    try {
      final res = await Api().get(
        '/places',
        params: {
          ...placesQuery(category: _kind, date: _date, guests: _guests, filters: _filters, lat: venues.userLat, lng: venues.userLng),
          'sort': _sort,
        },
      );
      if (!mounted || request != _request) return;
      final list = res.data is Map ? res.data['places'] : null;
      setState(() {
        _places = [
          for (final p in (list is List ? list : const []))
            if (p is Map) Map<String, dynamic>.from(p),
        ];
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = Api.failureMessage(e, fallback: tr('Places could not be loaded.'));
        _loading = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(Duration(days: _appointments || _classes ? daysAhead : 540)),
      helpText: _classes ? tr('Classes on which day?') : (_appointments ? tr('Open on which day?') : tr('Free on which date?')),
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
    _load();
  }

  Future<void> _pickGuests() async {
    final field = TextEditingController(text: _guests?.toString() ?? '');
    final value = await showAppSheet<int?>(
      context: context,
      builder: (sheet) => FormSheet(
        title: tr('How many guests?'),
        subtitle: tr('Only places with room for them are shown.'),
        submitLabel: tr('Show places'),
        cancelLabel: tr('Any number'),
        onSubmit: () => Navigator.pop(sheet, int.tryParse(field.text.trim()) ?? 0),
        children: [
          AppTextField(
            controller: field,
            label: tr('Guests'),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofocus: true,
          ),
        ],
      ),
    );
    field.dispose();
    if (!mounted) return;
    setState(() => _guests = (value ?? 0) > 0 ? value : null);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    final kinds =
        widget.kinds ??
        (_services
            ? (_serviceKinds.isNotEmpty ? [for (final k in _serviceKinds) '${k['key']}'] : serviceKinds)
            : (_kinds.isNotEmpty ? [for (final k in _kinds) '${k['key']}'] : sessionKinds));
    final shown = placesMatching(_places, widget.query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Each kind of the section as a tile with its icon, like Sports' sport tiles.
        SizedBox(
          height: 100,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            itemCount: kinds.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final k = kinds[i];
              final on = _kind == k;
              return Semantics(
                button: true,
                selected: on,
                identifier: 'kind_$k',
                label: _tab(k),
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () {
                    if (on) return;
                    HapticFeedback.selectionClick();
                    setState(() {
                      _kind = k;
                      _filters.clear();
                    });
                    _load();
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: inTamil ? 112 : 100,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    decoration: BoxDecoration(
                      color: on ? brand.primary : brand.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Icon(placeIcon(k), size: 24, color: on ? Colors.white : brand.primary),
                        Text(_tab(k),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, height: 1.15, fontWeight: FontWeight.w800, color: on ? Colors.white : brand.primary)),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Text(
            _classes ? tr('Classes near you') : _visits ? tr('They come to you') : (_appointments ? tr('Book a time') : (_services ? tr('Services for your event') : tr('Book a place for your event'))),
            style: AppFonts.display(fontSize: 20, color: brand.ink),
          ),
        ),
        // Nearby, best rated, lowest price: as Sports' Nearby / Best review.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              for (final sort in sectionSorts)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(sectionSortLabel(sort)),
                    selected: _sort == sort,
                    selectedColor: brand.primary,
                    showCheckmark: false,
                    labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _sort == sort ? Colors.white : brand.ink),
                    onSelected: (_) {
                      if (_sort == sort) return;
                      setState(() => _sort = sort);
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              InputChip(
                avatar: const Icon(Icons.event_rounded, size: 18),
                label: Text(_date == null ? (_appointments || _classes ? tr('Any day') : tr('Any date')) : '${_classes ? 'Classes on' : (_appointments ? 'Open' : 'Free on')} ${trDay(_date!)}'),
                selected: _date != null,
                onPressed: _pickDate,
                onDeleted: _date == null
                    ? null
                    : () {
                        setState(() => _date = null);
                        _load();
                      },
              ),
              if (!_services) const SizedBox(width: 8),
              if (!_services)
                InputChip(
                  avatar: const Icon(Icons.groups_rounded, size: 18),
                  label: Text(_guests == null ? tr('Guests') : '$_guests guests'),
                  selected: _guests != null,
                  onPressed: _pickGuests,
                ),
              for (final (label, key, value) in quickFilters(_kindInfo)) ...[
                const SizedBox(width: 8),
                FilterChip(
                  label: Text(label),
                  selected: _filters[key] == value,
                  onSelected: (on) {
                    setState(() => on ? _filters[key] = value : _filters.remove(key));
                    _load();
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(20),
            child: LoadError(message: _error!, onRetry: _load),
          )
        else if (_loading && _places.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: AppLoader())
        else if (shown.isEmpty && _places.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 16),
            child: Text(trf('Nothing matches “{0}”.', [widget.query.trim()]), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary, fontSize: 15)),
          )
        else if (_places.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 32, 32, 16),
            child: Column(
              children: [
                Icon(Icons.storefront_outlined, size: 40, color: brand.primary.withValues(alpha: 0.5)),
                const SizedBox(height: 12),
                Text(
                  _date != null || _guests != null || _filters.isNotEmpty
                      ? (_classes
                            ? tr('No batches with seats meet on that day. Try another day.')
                            : _appointments
                            ? (_visits ? tr('None of these work on that day. Try another day.') : tr('None of these open on that day. Try another day.'))
                            : trf('No {0} match. Try another date or fewer filters.', [_tab(_kind).toLowerCase()]))
                      : trf('No {0} on KoCourt near you yet.', [_tab(_kind).toLowerCase()]),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 15),
                ),
              ],
            ),
          )
        else
          for (final p in shown)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: PlaceCard(place: p, capacityLabel: _kindInfo?['capacity_label'], date: _date),
            ),
      ],
    );
  }
}

class PlaceCard extends StatelessWidget {
  const PlaceCard({super.key, required this.place, this.capacityLabel, this.date});
  final Map<String, dynamic> place;
  final Object? capacityLabel;
  final DateTime? date;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    final image = photoLink(place['image_url']);
    final km = num.tryParse('${place['distance_km'] ?? ''}');
    final facts = placeFacts(place, capacityLabel: capacityLabel);
    final service = isServiceBusiness(place['category']);
    final visit = isVisitBusiness(place['category']);
    final classes = isClassBusiness(place['category']);
    final appointment = isAppointmentBusiness(place['category']) || visit;
    final price = classes
        ? classFromPrice(place['from_price'])
        : appointment
        ? appointmentFromPrice(place['from_price'])
        : (service ? serviceFromPrice(place['from_price']) : fromPrice(place['from_price']));
    final today = appointment && !visit ? hoursToday(place['hours']) : '';
    final free = int.tryParse('${place['free_sessions'] ?? ''}');
    final travel = service || visit ? travelLine(place['area_km']) : null;
    final rating = ratingLine(place);
    final when = date == null ? freeWhenLine(place) : '';
    return Semantics(
      button: true,
      label: trf('Open {0}', [place['name']]),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/places/${place['id']}'),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.playerBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 150,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      image.isNotEmpty
                          ? Image.network(
                              image,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => _PlaceArt(category: '${place['category']}'),
                            )
                          : _PlaceArt(category: '${place['category']}'),
                      // The price on the photo, as on a Sports card.
                      if (price != null)
                        Positioned(
                          left: 12,
                          bottom: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6)]),
                            child: Text(price, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: brand.ink)),
                          ),
                        ),
                      if (rating.isNotEmpty)
                        Positioned(
                          right: 12,
                          top: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                            child: Text(rating, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFB45309))),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${place['name']}',
                              style: AppFonts.display(fontSize: 18, color: brand.ink),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (place['instant_booking'] == true)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: AppColors.secondary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
                              child: Text(
                                classes ? tr('Join now') : tr('Book now'),
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.secondary),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if ('${place['location'] ?? ''}'.isNotEmpty) '${place['location']}',
                          if (km != null) '${km.toStringAsFixed(km < 10 ? 1 : 0)} km',
                          ?travel,
                        ].join(' · '),
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (facts.isNotEmpty) ...[const SizedBox(height: 6), Text(facts, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14))],
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          // When it is next free (the price is on the photo).
                          Expanded(
                            child: when.isEmpty
                                ? const SizedBox.shrink()
                                : Row(
                                    children: [
                                      Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle)),
                                      const SizedBox(width: 6),
                                      Flexible(child: Text(when, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF15803D)))),
                                    ],
                                  ),
                          ),
                          if (today.isNotEmpty)
                            Text(
                              today,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: today.startsWith('Open now') ? AppColors.secondary : AppColors.textSecondary,
                              ),
                            ),
                          if (classes && classSeatsLine(place).isNotEmpty)
                            Text(
                              classSeatsLine(place),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: place['with_seats'] == 0 ? AppColors.textSecondary : AppColors.secondary,
                              ),
                            ),
                          if (date != null && free != null && !appointment && !classes)
                            Text(
                              service ? (free > 0 ? tr('Free that day') : tr('Booked that day')) : (free == 1 ? tr('1 session free') : trf('{0} sessions free', [free])),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.secondary),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The icon of a kind of business, for its tile and a card without a photo.
IconData placeIcon(String category) => switch (category) {
  'farmhouse' => Icons.cottage_outlined,
  'studio' => Icons.photo_camera_outlined,
  'community_hall' => Icons.groups_outlined,
  'temple_hall' => Icons.temple_hindu_outlined,
  _ when isServiceBusiness(category) => serviceIcon(category),
  _ when isAppointmentBusiness(category) => appointmentIcon(category),
  _ when isVisitBusiness(category) => visitIcon(category),
  _ when isClassBusiness(category) => classIcon(category),
  _ => Icons.celebration_outlined,
};

/// A plain picture for a place with no photo yet.
class _PlaceArt extends StatelessWidget {
  const _PlaceArt({required this.category});
  final String category;

  @override
  Widget build(BuildContext context) {
    final icon = placeIcon(category);
    final brand = context.brand.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [brand.withValues(alpha: 0.16), brand.withValues(alpha: 0.05)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Center(child: Icon(icon, size: 44, color: brand.withValues(alpha: 0.6))),
    );
  }
}
