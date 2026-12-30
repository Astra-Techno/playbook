import 'package:flutter/material.dart';
import '../bookings/ko_ticket.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'appointment_logic.dart' show durationWord;
import 'visit_logic.dart';
import 'visit_pin_screen.dart';
import '../../core/lang.dart';

/// The last look before booking a visit: the jobs, the day and window, the address and the
/// spot (where the customer chose on Home, or their GPS now), and a note. The spot must be
/// within the business's travel distance. Pops the new visit's id.
class VisitConfirmSheet extends StatefulWidget {
  const VisitConfirmSheet({
    super.key,
    required this.placeId,
    required this.place,
    required this.day,
    required this.from,
    required this.to,
    required this.serviceIds,
    required this.services,
    required this.total,
    this.placeLat,
    this.placeLng,
    this.areaKm,
    this.urgent,
    this.repeats = const [],
  });
  /// Today's urgent visit, when the customer picked "as soon as possible".
  final Map<String, dynamic>? urgent;
  /// The repeats the business offers (every 3 or 6 months).
  final List<int> repeats;
  final int placeId;
  final Map place;
  final DateTime day;
  final String from;
  final String to;
  final List<int> serviceIds;
  final String services;
  final num total;
  final Object? placeLat;
  final Object? placeLng;
  final Object? areaKm;

  @override
  State<VisitConfirmSheet> createState() => _VisitConfirmSheetState();
}

class _VisitConfirmSheetState extends State<VisitConfirmSheet> {
  final _address = TextEditingController();
  final _note = TextEditingController();
  double? _lat;
  double? _lng;
  /// 'home' (the area chosen on Home), 'gps' or 'map'.
  String _source = 'home';
  bool get _gps => _source == 'gps';
  bool _locating = false;
  bool _busy = false;
  int? _repeat;

  @override
  void initState() {
    super.initState();
    final venues = context.read<VenueProvider>();
    _lat = venues.userLat;
    _lng = venues.userLng;
  }

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _useGps() async {
    setState(() => _locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (!mounted) return;
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        context.toastError(tr('Allow location for KoCourt in your phone settings, or book from Home with your area chosen.'));
        setState(() => _locating = false);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
      if (!mounted) return;
      setState(() {
        _lat = pos.latitude;
        _lng = pos.longitude;
        _source = 'gps';
        _locating = false;
      });
    } catch (e) {
      if (!mounted) return;
      context.toastError(tr('Could not find where you are. Try again outside, or near a window.'));
      setState(() => _locating = false);
    }
  }

  Future<void> _pin() async {
    final spot = await Navigator.of(context).push<({double lat, double lng})>(
      MaterialPageRoute(
        builder: (_) => VisitPinScreen(
          lat: _lat,
          lng: _lng,
          placeLat: widget.placeLat,
          placeLng: widget.placeLng,
          areaKm: widget.areaKm,
          placeName: '${widget.place['name'] ?? 'they'}',
        ),
      ),
    );
    if (spot == null || !mounted) return;
    setState(() {
      _lat = spot.lat;
      _lng = spot.lng;
      _source = 'map';
    });
  }

  Future<void> _send() async {
    final error = addressError(_address.text);
    if (error != null) {
      context.toastError(error);
      return;
    }
    if (_lat == null || _lng == null) {
      context.toastError(mapsOn ? tr('Pin your spot on the map so they can find you.') : tr('Tap "Use my current location" so they can find you.'));
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await Api().post(
        '/places/${widget.placeId}/visits',
        data: visitBookBody(
          day: widget.day,
          window: widget.from,
          serviceIds: widget.serviceIds,
          address: _address.text,
          lat: _lat!,
          lng: _lng!,
          note: _note.text,
          urgent: widget.urgent != null,
          repeatMonths: _repeat,
        ),
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess('${res.data['message'] ?? 'Booked. Pay after the work.'}');
      Navigator.pop(context, ((res.data['visit'] as Map?)?['id'] as num?)?.toInt());
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not book. Try another window.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = reach(fromLat: widget.placeLat, fromLng: widget.placeLng, lat: _lat, lng: _lng, areaKm: widget.areaKm);
    final line = reachLine(r, widget.areaKm);
    return FormSheet(
      title: tr('Book this visit?'),
      subtitle: widget.urgent != null
          ? '${widget.place['name']}\n${tr('Today')}, ${urgentLine(widget.urgent!).toLowerCase()}'
          : '${widget.place['name']}\n${trDay(widget.day)}, arriving ${clockRange(widget.from, widget.to)}',
      submitLabel: _busy ? tr('Booking…') : tr('Book visit'),
      onSubmit: _busy || !r.inArea ? null : _send,
      children: [
        Text(widget.services, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(
          trf('{0} to pay after the work. Nothing to pay now. Extra parts or work are agreed with you first.', [rupees(widget.total + (widget.urgent != null ? (num.tryParse('${widget.urgent!['fee'] ?? 0}') ?? 0) : 0))]),
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        if (widget.urgent != null && urgentFeeLine(widget.urgent!).isNotEmpty) Text(urgentFeeLine(widget.urgent!), style: const TextStyle(color: AppColors.textSecondary)),
        if (widget.repeats.isNotEmpty) ...[
          Text(tr('How often?'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Wrap(
            spacing: 8,
            children: [
              for (final m in <int?>[null, ...widget.repeats])
                ChoiceChip(label: Text(repeatWord(m)), selected: _repeat == m, onSelected: (_) => setState(() => _repeat = m)),
            ],
          ),
          if (_repeat != null) Text(tr('We remind you a week before the next visit is due.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
        AppTextField(controller: _address, label: tr('Address'), hint: tr('House number, street, area, landmark'), maxLength: 200, maxLines: 2),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: r.inArea ? AppColors.playerSurface : AppColors.warningLight,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.playerBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(_gps ? Icons.my_location : (_source == 'map' ? Icons.push_pin_outlined : Icons.place_outlined), size: 18, color: AppColors.textSecondary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      spotWord(_source, set: _lat != null),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              if (line.isNotEmpty) Text(line, style: TextStyle(color: r.inArea ? AppColors.textSecondary : AppColors.error)),
              // A pin on the map is the most exact; it is offered first when the app has maps.
              if (mapsOn)
                TextButton.icon(
                  onPressed: _pin,
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: Text(_source == 'map' ? tr('Move the pin') : tr('Set the spot on a map')),
                ),
              if (!_gps)
                TextButton.icon(
                  onPressed: _locating ? null : _useGps,
                  icon: const Icon(Icons.my_location, size: 18),
                  label: Text(_locating ? tr('Finding you…') : tr('Use my current location')),
                ),
              if (!_gps) Text(tr('Best when you are at the address now.'), style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
        ),
        AppTextField(controller: _note, label: tr('Note for them (optional)'), hint: tr('AC make, floor, what is wrong…'), maxLength: 300, maxLines: 2),
        Text(
          tr('Plans change? Cancel from Bookings before the window starts, so it goes to someone else.'),
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// One visit: when they come, who, what, the total to pay after the work, the address;
/// call, cancel (free until the window starts), book again.
class VisitScreen extends StatefulWidget {
  const VisitScreen({super.key, required this.visitId});
  final int visitId;

  @override
  State<VisitScreen> createState() => _VisitScreenState();
}

class _VisitScreenState extends State<VisitScreen> {
  Map<String, dynamic>? _v;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/visits/${widget.visitId}');
      if (!mounted) return;
      setState(() {
        _v = Map<String, dynamic>.from(res.data['visit'] as Map);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: tr('This visit could not be loaded.')));
    }
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Cancel this visit?')),
        content: Text(tr('They are told, and the window goes to someone else. Nothing was paid, so there is nothing to refund.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Keep it'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Cancel it'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await Api().post('/visits/${widget.visitId}/cancel', data: const {});
      if (!mounted) return;
      context.toastSuccess('${res.data['message'] ?? 'Visit cancelled.'}');
      setState(() {
        _v = Map<String, dynamic>.from(res.data['visit'] as Map);
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not cancel it.')));
      setState(() => _busy = false);
    }
  }

  /// Every 3 or 6 months: when the next visit is due, and a way to stop the reminder.
  Widget _repeatBox(Map<String, dynamic> v) {
    final due = DateTime.tryParse('${v['next_due']}');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          const Icon(Icons.autorenew_rounded),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${repeatWord((v['repeat_months'] as num).toInt())}. ${due == null ? '' : trf('Next one due {0}; we remind you a week before.', [ticketDate(due)])}',
              style: const TextStyle(fontSize: 13.5),
            ),
          ),
          TextButton(onPressed: _busy ? null : _stopRepeat, child: Text(tr('Stop'))),
        ],
      ),
    );
  }

  Future<void> _stopRepeat() async {
    final id = _v?['id'];
    setState(() => _busy = true);
    try {
      final res = await Api().post('/visits/$id/repeat', data: {'months': 0});
      if (!mounted) return;
      context.toastSuccess(tr('You will not be reminded.'));
      setState(() {
        _v = Map<String, dynamic>.from(res.data['visit'] as Map);
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not change it.')));
      setState(() => _busy = false);
    }
  }

  /// They come to the customer: nothing to scan, so the ticket says when they arrive.
  Widget _ticket(Map<String, dynamic> v) {
    final start = ticketTime(v['start']);
    final end = ticketTime(v['end']);
    final now = DateTime.now();
    final live = v['status'] == 'confirmed' && ticketLive('${v['status']}', end, now);
    return KoTicket(
      name: '${v['place'] ?? ''}',
      photo: '${v['photo'] ?? ''}',
      kind: '${v['kind'] ?? ''}',
      area: '${v['address'] ?? ''}',
      badge: ticketBadge('${v['status']}', start, end, now),
      dimmed: !live,
      facts: [
        if (start != null) TicketFact(ticketWeekday(start), ticketDate(start)),
        if (start != null) TicketFact(v['urgent'] == true ? tr('Urgent') : tr('Arrives'), ticketTimeRange(start, end)),
        if (v['repeat_months'] is num) TicketFact(tr('Repeat'), trf('{0} months', ['${v['repeat_months']}'])),
        TicketFact(tr('To pay'), rupees(v['total'])),
      ],
      noQr: live ? tr('They come to your address') : null,
      footer: ['#${v['id']}', tr('Pay after the work')].join(' · '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final start = v == null ? null : ticketTime(v['start']);
    final end = v == null ? null : ticketTime(v['end']);
    final live = v != null && v['status'] == 'confirmed' && ticketLive('${v['status']}', end, DateTime.now());
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(title: Text(tr('Your ticket')), backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : v == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _ticket(v),
                  if (v['next_due'] != null) ...[
                    const SizedBox(height: 12),
                    _repeatBox(v),
                  ],
                  const SizedBox(height: 16),
                  TicketActions(actions: [
                    if (live && start != null)
                      (Icons.event_available_rounded, tr('Calendar'),
                          () => openCalendar(context, calendarLink(title: '${v['place'] ?? ''}', start: start, end: end, where: '${v['address'] ?? ''}', details: '${v['services'] ?? ''}'))),
                    if ('${v['contact_phone'] ?? ''}'.trim().isNotEmpty) (Icons.call_rounded, tr('Call'), () => callPlace(context, '${v['contact_phone']}')),
                    if (v['place_id'] != null) (Icons.storefront_rounded, tr('Their page'), () => context.push('/places/${v['place_id']}')),
                  ]),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.playerBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        VisitStateBadge(state: visitState(v)),
                        if ('${v['address'] ?? ''}'.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.home_outlined, size: 18, color: AppColors.textSecondary),
                                const SizedBox(width: 6),
                                Expanded(child: Text('${v['address']}')),
                              ],
                            ),
                          ),
                        const Divider(height: 28),
                        for (final i in (v['items'] as List? ?? const []))
                          if (i is Map)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Expanded(child: Text('${i['name']} · ${durationWord(i['minutes'])}')),
                                  Text(rupees(i['price'])),
                                ],
                              ),
                            ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(v['status'] == 'cancelled' ? tr('Total') : tr('To pay after the work'), style: const TextStyle(fontWeight: FontWeight.w800)),
                            ),
                            Text(rupees(v['total']), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ],
                        ),
                        if (v['status'] == 'confirmed')
                          Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              tr('Extra parts or work are agreed with you before they start.'),
                              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ),
                        if ('${v['note'] ?? ''}'.trim().isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(trf('Your note: {0}', [v['note']]), style: const TextStyle(color: AppColors.textSecondary)),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),
                  if (v['can_cancel'] == true)
                    OutlinedButton(
                      onPressed: _busy ? null : _cancel,
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
                      child: Text(_busy ? tr('Cancelling…') : tr('Cancel visit')),
                    ),
                  if (v['status'] != 'confirmed' && v['place_id'] != null)
                    FilledButton(onPressed: () => context.push('/places/${v['place_id']}'), child: Text(tr('Book again'))),
                ],
              ),
            ),
    );
  }
}

class VisitStateBadge extends StatelessWidget {
  const VisitStateBadge({super.key, required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    // The state arrives in the chosen language, so compare it with the same words.
    bool isOneOf(List<String> english) => english.map(tr).contains(state);
    final color = isOneOf(['Cancelled', 'Missed'])
        ? AppColors.error
        : isOneOf(['Booked', 'On the way', 'Done'])
            ? AppColors.secondary
            : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
      child: Text(
        state,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }
}

/// A visit in Bookings: when, who, what; tapping opens it.
class VisitCard extends StatelessWidget {
  const VisitCard({super.key, required this.booking});
  final Map<String, dynamic> booking;

  @override
  Widget build(BuildContext context) {
    final v = visitFromBooking(booking);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => context.push('/visits/${v['id']}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: context.brand.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                  child: Icon(visitIcon('${v['category'] ?? ''}'), color: context.brand.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${v['place'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text(visitWhen(v), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                      Text(visitLine(v), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
                VisitStateBadge(state: visitState(v)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
