import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import '../court_details/venue_contact.dart';
import 'places_logic.dart';
import '../../core/lang.dart';

/// A wedding or event service (a caterer, a photographer…): what it offers, how far it
/// travels, and a month showing which dates still have room. The family picks dates and the
/// hours of their event, says where it is, and sends one enquiry; the business replies with
/// a price.
class ServiceView extends StatefulWidget {
  const ServiceView({super.key, required this.placeId, required this.data, this.fields});
  final int placeId;
  final Map<String, dynamic> data;
  final List? fields;

  @override
  State<ServiceView> createState() => _ServiceViewState();
}

class _ServiceViewState extends State<ServiceView> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Map<String, Map<String, dynamic>> _days = const {};
  bool _monthLoading = false;
  String? _monthError;

  /// Chosen dates, by 'YYYY-MM-DD', each with the hours of the event.
  final Map<String, ServiceDate> _picked = {};

  Map get _place => (widget.data['place'] as Map?) ?? const {};
  Map get _profile => (widget.data['profile'] as Map?) ?? const {};
  Map get _category => (widget.data['category'] as Map?) ?? const {};
  Map get _service => (widget.data['service'] as Map?) ?? const {};

  @override
  void initState() {
    super.initState();
    _loadMonth();
  }

  Future<void> _loadMonth() async {
    setState(() {
      _monthLoading = true;
      _monthError = null;
    });
    final month = _month;
    try {
      final res = await Api().get('/places/${widget.placeId}/calendar', params: {'month': ym(month)});
      if (!mounted || month != _month) return;
      setState(() {
        _days = calendarDays(res.data);
        _monthLoading = false;
      });
    } catch (e) {
      if (!mounted || month != _month) return;
      setState(() {
        _monthError = Api.failureMessage(e, fallback: tr('The calendar could not be loaded.'));
        _monthLoading = false;
      });
    }
  }

  void _shiftMonth(int by) {
    setState(() => _month = DateTime(_month.year, _month.month + by));
    _loadMonth();
  }

  void _toggle(String date) {
    setState(() {
      if (_picked.remove(date) != null) return;
      if (_picked.length >= 7) {
        context.toastError(tr('Choose up to 7 dates'));
        return;
      }
      // A new date starts with the hours of the last one chosen: most events keep the same times.
      final last = _picked.values.isEmpty ? null : _picked.values.last;
      _picked[date] = ServiceDate(date, from: last?.from ?? '06:00', to: last?.to ?? '22:00');
    });
  }

  Future<void> _pickTime(ServiceDate d, bool start) async {
    final now = (start ? d.from : d.to).split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(now[0]), minute: int.parse(now[1])),
      helpText: start ? tr('Event starts') : tr('Event ends'),
    );
    if (t == null || !mounted) return;
    final value = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    setState(() => start ? d.from = value : d.to = value);
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    final image = '${_place['image_url'] ?? ''}';
    final facts = placeFacts({
      'capacity': _profile['capacity'],
      'details': _profile['details'],
      'category': _category['key'],
    }, capacityLabel: _category['capacity_label']);
    final details = detailLines(_profile['details'], widget.fields);
    final terms = termsLine(_profile);
    final price = serviceFromPrice(_service['price_from']);
    final travel = travelLine(_service['area_km']);
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 180,
            backgroundColor: Colors.white,
            flexibleSpace: FlexibleSpaceBar(
              background: image.isNotEmpty
                  ? Image.network(image, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())
                  : DecoratedBox(
                      decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.12)),
                      child: Icon(serviceIcon('${_category['key']}'), size: 56, color: brand.primary.withValues(alpha: 0.5)),
                    ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trLabel(_category).toUpperCase(),
                    style: TextStyle(fontSize: 12, letterSpacing: 0.6, fontWeight: FontWeight.w800, color: brand.primary),
                  ),
                  const SizedBox(height: 4),
                  Text('${_place['name']}', style: AppFonts.display(fontSize: 26, color: brand.ink)),
                  if ('${_place['location'] ?? ''}'.isNotEmpty) Text('${_place['location']}', style: const TextStyle(color: AppColors.textSecondary)),
                  if (price != null || travel != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      [?price, ?travel].join(' · '),
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: brand.primary),
                    ),
                  ],
                  if (facts.isNotEmpty) ...[const SizedBox(height: 6), Text(facts, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))],
                  if (terms.isNotEmpty) ...[const SizedBox(height: 4), Text(terms, style: const TextStyle(color: AppColors.textSecondary))],
                  if ('${_place['description'] ?? ''}'.trim().isNotEmpty) ...[const SizedBox(height: 10), Text('${_place['description']}')],
                  VenueContact(court: Map<String, dynamic>.from(_place)),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(tr('What they offer'), style: AppFonts.display(fontSize: 18, color: brand.ink)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final d in details)
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.playerBorder),
                            ),
                            child: Text(d, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                      ],
                    ),
                  ],
                  SizedBox(height: 24),
                  Text(tr('Pick your dates'), style: AppFonts.display(fontSize: 18, color: brand.ink)),
                  SizedBox(height: 2),
                  Text(
                    tr('Tap the dates of your event, set the hours, then send one enquiry. They reply with a price.'),
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                  SizedBox(height: 8),
                  _calendar(),
                  for (final d in (_picked.values.toList()..sort((a, b) => a.date.compareTo(b.date)))) _dateRow(d),
                  SizedBox(height: 120),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _picked.isEmpty ? null : _bar(),
    );
  }

  Widget _calendar() {
    final brand = context.brand;
    final now = DateTime.now();
    final canGoBack = _month.isAfter(DateTime(now.year, now.month));
    final months = [tr('January'), tr('February'), tr('March'), tr('April'), tr('May'), tr('June'), tr('July'), tr('August'), tr('September'), tr('October'), tr('November'), tr('December')];
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.playerBorder),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(onPressed: canGoBack ? () => _shiftMonth(-1) : null, icon: const Icon(Icons.chevron_left_rounded), tooltip: tr('Previous month')),
              Expanded(
                child: Text(
                  '${months[_month.month - 1]} ${_month.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right_rounded), tooltip: tr('Next month')),
            ],
          ),
          Row(
            children: [
              for (final w in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (_monthError != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: LoadError(message: _monthError!, onRetry: _loadMonth),
            )
          else
            AnimatedOpacity(
              opacity: _monthLoading ? 0.4 : 1,
              duration: const Duration(milliseconds: 150),
              child: Column(
                children: [
                  for (final week in monthWeeks(_month))
                    Row(children: [for (final d in week) Expanded(child: d == null ? const SizedBox(height: 50) : _cell(d, brand))]),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            alignment: WrapAlignment.center,
            children: [
              for (final (c, label) in [(AppColors.secondary, tr('Free')), (AppColors.textMuted, tr('Booked'))])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 4),
                    Text(label, style: const TextStyle(fontSize: 12)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cell(DateTime d, BrandTokens brand) {
    final key = ymd(d);
    final state = serviceDayState(_days[key]);
    final picked = _picked.containsKey(key);
    final enabled = state == 'free';
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: enabled || picked,
        selected: picked,
        label:
            '${trDay(d)}, ${switch (state) {
              'free' => 'free',
              'full' => 'booked',
              _ => 'not open',
            }}',
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled || picked ? () => _toggle(key) : null,
          child: Container(
            height: 46,
            decoration: BoxDecoration(color: picked ? brand.primary : null, borderRadius: BorderRadius.circular(10)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${d.day}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: picked ? Colors.white : (enabled ? AppColors.playerInk : AppColors.textMuted),
                    decoration: state == 'full' ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 3),
                if (state == 'free' || state == 'full')
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: picked ? Colors.white : (enabled ? AppColors.secondary : AppColors.textMuted), shape: BoxShape.circle),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dateRow(ServiceDate d) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.playerBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trDay(DateTime.parse(d.date)), style: const TextStyle(fontWeight: FontWeight.w800)),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(onPressed: () => _pickTime(d, true), child: Text(hoursLine(d.from, d.from).split(' – ').first)),
                    Text(tr('to')),
                    TextButton(onPressed: () => _pickTime(d, false), child: Text(hoursLine(d.to, d.to).split(' – ').first)),
                    if (d.nextDay) Text(tr('(next day)'), style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
              ],
            ),
          ),
          IconButton(tooltip: tr('Remove this date'), onPressed: () => _toggle(d.date), icon: const Icon(Icons.close_rounded)),
        ],
      ),
    );
  }

  Widget _bar() {
    final n = _picked.length;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.playerBorder)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n == 1 ? '1 date' : '$n dates', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(tr('They reply with a price'), style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
              ),
            ),
            FilledButton(onPressed: _openEnquiry, child: Text(tr('Send enquiry'))),
          ],
        ),
      ),
    );
  }

  Future<void> _openEnquiry() async {
    if (!context.read<AuthProvider>().isLoggedIn) {
      context.push('/login?return=1');
      return;
    }
    final dates = _picked.values.toList()..sort((a, b) => a.date.compareTo(b.date));
    final sent = await showAppSheet<bool>(
      context: context,
      builder: (_) => _ServiceEnquirySheet(
        placeId: widget.placeId,
        dates: dates,
        kind: '${_category['key'] ?? ''}',
        kindLabel: trLabel(_category),
        lat: double.tryParse('${_place['lat'] ?? ''}'),
        lng: double.tryParse('${_place['lng'] ?? ''}'),
      ),
    );
    if (!mounted || sent != true) return;
    setState(_picked.clear);
    context.push('/enquiries');
    _loadMonth();
  }
}

/// A plain icon for a kind of service with no photo yet.
IconData serviceIcon(String kind) => switch (kind) {
  'caterer' || 'sweets_bulk' => Icons.restaurant_rounded,
  'photographer' => Icons.photo_camera_outlined,
  'nadaswaram' || 'sound_light' => Icons.music_note_rounded,
  'flower_decoration' || 'decorator' || 'pandal' => Icons.local_florist_outlined,
  'bridal_makeup' || 'mehendi' => Icons.face_retouching_natural_outlined,
  'invitation_print' => Icons.mail_outline_rounded,
  'return_gifts' => Icons.redeem_rounded,
  'painter' => Icons.format_paint_outlined,
  'mason' => Icons.construction_rounded,
  'waterproofing' => Icons.roofing_outlined,
  'welding' => Icons.hardware_outlined,
  'cctv' => Icons.videocam_outlined,
  'solar' => Icons.solar_power_outlined,
  'borewell_drilling' => Icons.water_damage_outlined,
  'packers_movers' => Icons.local_shipping_outlined,
  'interior_designer' => Icons.chair_outlined,
  'wedding_planner' => Icons.event_note_outlined,
  'band' => Icons.music_note_rounded,
  'anchor' => Icons.mic_outlined,
  'cake_order' => Icons.cake_outlined,
  _ => Icons.celebration_outlined,
};

/// The event: what it is, guests, where it is (a hall they booked here, or an address), a
/// message; then the enquiry, to this business and, if the family picks them, up to two more
/// of the same kind to compare prices. Pops true once sent.
class _ServiceEnquirySheet extends StatefulWidget {
  const _ServiceEnquirySheet({required this.placeId, required this.dates, this.kind = '', this.kindLabel = '', this.lat, this.lng});
  final int placeId;
  final List<ServiceDate> dates;
  final String kind;
  final String kindLabel;
  final double? lat;
  final double? lng;

  @override
  State<_ServiceEnquirySheet> createState() => _ServiceEnquirySheetState();
}

class _ServiceEnquirySheetState extends State<_ServiceEnquirySheet> {
  final _event = TextEditingController();
  final _guests = TextEditingController();
  final _where = TextEditingController();
  final _message = TextEditingController();
  List<({int placeId, String name, List<String> dates})> _halls = const [];
  int? _hall;
  bool _busy = false;
  List<Map<String, dynamic>> _others = const [];
  final Set<int> _also = {};

  @override
  void initState() {
    super.initState();
    _loadHalls();
    _loadOthers();
  }

  /// Others of the same kind with room on the first date, near the family (or near this business).
  Future<void> _loadOthers() async {
    if (widget.kind.isEmpty) return;
    final venues = context.read<VenueProvider>();
    try {
      final res = await Api().get(
        '/places',
        params: placesQuery(
          category: widget.kind,
          date: DateTime.parse(widget.dates.first.date),
          lat: venues.userLat ?? widget.lat,
          lng: venues.userLng ?? widget.lng,
        ),
      );
      if (mounted) setState(() => _others = otherChoices(res.data, widget.placeId));
    } catch (_) {
      // Then it goes to this business alone.
    }
  }

  /// The family's booked halls, those on the chosen dates first, and picked when one matches.
  Future<void> _loadHalls() async {
    try {
      final res = await Api().get('/enquiries/mine');
      if (!mounted) return;
      final wanted = {for (final d in widget.dates) d.date};
      final halls = bookedHalls(myEnquiries(res.data))..sort((a, b) => (b.dates.any(wanted.contains) ? 1 : 0) - (a.dates.any(wanted.contains) ? 1 : 0));
      setState(() {
        _halls = halls;
        final match = halls.where((h) => h.dates.any(wanted.contains)).firstOrNull;
        _hall ??= match?.placeId;
      });
    } catch (_) {
      // No halls to offer: the family types the address.
    }
  }

  @override
  void dispose() {
    for (final c in [_event, _guests, _where, _message]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final r = serviceEnquiryBody(
      dates: widget.dates,
      eventType: _event.text,
      guests: _guests.text,
      message: _message.text,
      venueCourtId: _hall,
      venueText: _where.text,
    );
    if (r.error != null) {
      context.toastError(r.error!);
      return;
    }
    setState(() => _busy = true);
    try {
      if (_also.isEmpty) {
        await Api().post('/places/${widget.placeId}/enquiries', data: r.body);
      } else {
        final res = await Api().post('/enquiries/several', data: {...?r.body, 'place_ids': [widget.placeId, ..._also]});
        if (!mounted) return;
        final refused = res.data is Map ? res.data['refused'] : null;
        HapticFeedback.mediumImpact();
        context.toastSuccess('${res.data is Map ? res.data['message'] : 'Enquiries sent.'}');
        if (refused is List && refused.isNotEmpty) {
          context.toastError([for (final x in refused) if (x is Map) '${x['place']}: ${x['message']}'].join('\n'));
        }
        Navigator.pop(context, true);
        return;
      }
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess(tr('Enquiry sent. They will reply with a price.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: tr('The enquiry could not be sent.')));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: tr('Your event'),
      subtitle: [for (final d in widget.dates) '${trDay(DateTime.parse(d.date))} · ${hoursLine(d.from, d.to)}'].join('\n'),
      submitLabel: _busy ? tr('Please wait…') : (_also.isEmpty ? tr('Send enquiry') : trf('Send to {0}', [_also.length + 1])),
      onSubmit: _busy ? null : _send,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [for (final t in eventTypes) ChoiceChip(label: Text(t), selected: _event.text == t, onSelected: (_) => setState(() => _event.text = t))],
        ),
        AppTextField(controller: _event, label: tr('Event'), hint: tr('Wedding, engagement, puja…'), maxLength: 60, onChanged: (_) => setState(() {})),
        AppTextField(
          controller: _guests,
          label: tr('Guests (optional)'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        Text(tr('Where is the event?'), style: TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final h in _halls) ChoiceChip(label: Text(h.name), selected: _hall == h.placeId, onSelected: (_) => setState(() => _hall = h.placeId)),
            ChoiceChip(label: Text(tr('Another place')), selected: _hall == null, onSelected: (_) => setState(() => _hall = null)),
          ],
        ),
        if (_hall == null) AppTextField(controller: _where, label: tr('Address of the event'), hint: tr('Hall name or house address, town'), maxLength: 200),
        AppTextField(controller: _message, label: tr('Message (optional)'), hint: tr('Menu, style, anything they should know…'), maxLines: 3, maxLength: 500),
        if (_others.isNotEmpty) ...[
          Text(
            trf('Also ask {0} near you (optional)', [widget.kindLabel.isEmpty ? 'others' : widget.kindLabel.toLowerCase()]),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            trf('Compare prices: up to {0} more get the same enquiry. When you pay one, the others are told and your dates there are freed.', [maxSeveral - 1]),
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final p in _others)
                ChoiceChip(
                  label: Text([p['name'], if (p['distance_km'] != null) '${p['distance_km']} km'].join(' · ')),
                  selected: _also.contains(p['id']),
                  onSelected: !_also.contains(p['id']) && _also.length >= maxSeveral - 1
                      ? null
                      : (on) => setState(() => on ? _also.add(p['id'] as int) : _also.remove(p['id'])),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
