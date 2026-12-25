import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'places_logic.dart';
import 'service_view.dart' show serviceIcon;

/// Halls, farm houses and studios near the player, for Home's "Halls" side: the kind of
/// place, a date it must be free on, guests, quick filters, then the places.
class PlacesBody extends StatefulWidget {
  const PlacesBody({super.key});

  @override
  State<PlacesBody> createState() => _PlacesBodyState();
}

class _PlacesBodyState extends State<PlacesBody> {
  List<Map<String, dynamic>> _kinds = const [];
  List<Map<String, dynamic>> _serviceKinds = const [];
  String _kind = 'hall';

  /// Places rented by the session, or wedding and event services priced per job.
  bool _services = false;
  DateTime? _date;
  int? _guests;
  final Map<String, String> _filters = {};
  List<Map<String, dynamic>> _places = const [];
  bool _loading = true;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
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
        });
      }
    } catch (_) {
      // The tabs fall back to the three known kinds; filters just don't show.
    }
  }

  Map<String, dynamic>? get _kindInfo => [..._kinds, ..._serviceKinds].where((k) => k['key'] == _kind).firstOrNull;

  String _tab(String key) => _services ? '${_serviceKinds.where((k) => k['key'] == key).firstOrNull?['label'] ?? key}' : kindTab(key);

  void _chooseGroup(bool services) {
    if (services == _services) return;
    setState(() {
      _services = services;
      _kind = services ? (_serviceKinds.isNotEmpty ? '${_serviceKinds.first['key']}' : serviceKinds.first) : 'hall';
      _filters.clear();
    });
    _load();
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
        params: placesQuery(category: _kind, date: _date, guests: _guests, filters: _filters, lat: venues.userLat, lng: venues.userLng),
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
        _error = Api.failureMessage(e, fallback: 'Places could not be loaded.');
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
      lastDate: now.add(const Duration(days: 540)),
      helpText: 'Free on which date?',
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
        title: 'How many guests?',
        subtitle: 'Only places with room for them are shown.',
        submitLabel: 'Show places',
        cancelLabel: 'Any number',
        onSubmit: () => Navigator.pop(sheet, int.tryParse(field.text.trim()) ?? 0),
        children: [
          AppTextField(
            controller: field,
            label: 'Guests',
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
    final kinds = _services
        ? (_serviceKinds.isNotEmpty ? [for (final k in _serviceKinds) '${k['key']}'] : serviceKinds)
        : (_kinds.isNotEmpty ? [for (final k in _kinds) '${k['key']}'] : sessionKinds);
    final loggedIn = context.watch<AuthProvider>().isLoggedIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(_services ? 'Services for your event' : 'Book a place for your event', style: AppFonts.display(fontSize: 18, color: brand.ink)),
              ),
              if (loggedIn)
                TextButton.icon(
                  onPressed: () => context.push('/enquiries'),
                  icon: const Icon(Icons.forum_outlined, size: 18),
                  label: const Text('My enquiries'),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Halls & places'), icon: Icon(Icons.celebration_outlined, size: 18)),
              ButtonSegment(value: true, label: Text('Wedding services'), icon: Icon(Icons.room_service_outlined, size: 18)),
            ],
            selected: {_services},
            onSelectionChanged: (v) => _chooseGroup(v.first),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Row(
            children: [
              for (final k in kinds)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_tab(k)),
                    selected: _kind == k,
                    onSelected: (_) {
                      setState(() {
                        _kind = k;
                        _filters.clear();
                      });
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
                label: Text(_date == null ? 'Any date' : 'Free on ${friendlyDay(_date!)}'),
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
                  label: Text(_guests == null ? 'Guests' : '$_guests guests'),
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
        else if (_places.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 32, 32, 16),
            child: Column(
              children: [
                Icon(Icons.storefront_outlined, size: 40, color: brand.primary.withValues(alpha: 0.5)),
                const SizedBox(height: 12),
                Text(
                  _date != null || _guests != null || _filters.isNotEmpty
                      ? 'No ${_tab(_kind).toLowerCase()} match. Try another date or fewer filters.'
                      : 'No ${_tab(_kind).toLowerCase()} on KoCourt near you yet.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 15),
                ),
              ],
            ),
          )
        else
          for (final p in _places)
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
    final image = '${place['image_url'] ?? ''}';
    final km = num.tryParse('${place['distance_km'] ?? ''}');
    final facts = placeFacts(place, capacityLabel: capacityLabel);
    final service = isServiceBusiness(place['category']);
    final price = service ? serviceFromPrice(place['from_price']) : fromPrice(place['from_price']);
    final free = int.tryParse('${place['free_sessions'] ?? ''}');
    final travel = service ? travelLine(place['area_km']) : null;
    return Semantics(
      button: true,
      label: 'Open ${place['name']}',
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/places/${place['id']}'),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 132,
                  child: image.isNotEmpty
                      ? Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _PlaceArt(category: '${place['category']}'),
                        )
                      : _PlaceArt(category: '${place['category']}'),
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
                              child: const Text(
                                'Book now',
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
                          if (price != null)
                            Expanded(
                              child: Text(
                                price,
                                style: TextStyle(fontWeight: FontWeight.w800, color: brand.primary),
                              ),
                            ),
                          if (date != null && free != null)
                            Text(
                              service ? (free > 0 ? 'Free that day' : 'Booked that day') : (free == 1 ? '1 session free' : '$free sessions free'),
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

/// A plain picture for a place with no photo yet.
class _PlaceArt extends StatelessWidget {
  const _PlaceArt({required this.category});
  final String category;

  @override
  Widget build(BuildContext context) {
    final icon = switch (category) {
      'farmhouse' => Icons.cottage_outlined,
      'studio' => Icons.photo_camera_outlined,
      _ when isServiceBusiness(category) => serviceIcon(category),
      _ => Icons.celebration_outlined,
    };
    final brand = context.brand.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [brand.withValues(alpha: 0.16), brand.withValues(alpha: 0.05)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Center(child: Icon(icon, size: 44, color: brand.withValues(alpha: 0.6))),
    );
  }
}

/// Which side of Home the player last chose: false for Play, true for Halls. Saved on the
/// device so Home opens where they left it.
final homeHalls = ValueNotifier<bool>(false);
const _homeSideKey = 'home_side';

Future<void> loadHomeSide() async {
  final prefs = await SharedPreferences.getInstance();
  homeHalls.value = prefs.getString(_homeSideKey) == 'halls';
}

Future<void> chooseHomeSide(bool halls) async {
  homeHalls.value = halls;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_homeSideKey, halls ? 'halls' : 'play');
}

/// "Play | Halls & more" at the top of Home.
class HomeSideSwitch extends StatelessWidget {
  const HomeSideSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    return ValueListenableBuilder<bool>(
      valueListenable: homeHalls,
      builder: (context, halls, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              for (final (side, label, icon) in [(false, 'Play', Icons.sports_tennis_rounded), (true, 'Halls & more', Icons.celebration_outlined)])
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: halls == side,
                    label: side ? 'Halls, farm houses and studios' : 'Play sports',
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () {
                        if (halls != side) {
                          HapticFeedback.selectionClick();
                          chooseHomeSide(side);
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: 40,
                        decoration: BoxDecoration(color: halls == side ? brand.primary : Colors.transparent, borderRadius: BorderRadius.circular(10)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 18, color: halls == side ? Colors.white : AppColors.textSecondary),
                            const SizedBox(width: 6),
                            Text(
                              label,
                              style: TextStyle(fontWeight: FontWeight.w800, color: halls == side ? Colors.white : AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
