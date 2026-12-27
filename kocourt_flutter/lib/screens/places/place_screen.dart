import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import '../court_details/venue_contact.dart';
import 'appointment_logic.dart' show appointmentKindsOf;
import 'visit_logic.dart' show visitKindsOf;
import 'class_logic.dart' show classKindsOf;
import 'class_view.dart' show ClassPlaceView;
import 'appointment_view.dart';
import 'places_logic.dart';
import 'service_view.dart';
import '../../core/lang.dart';

/// A hall, farm house or studio: what it offers, how to reach it, and a month of sessions.
/// The player picks sessions and sends an enquiry, or books and pays the advance when the
/// place takes instant bookings.
class PlaceScreen extends StatefulWidget {
  final int placeId;
  const PlaceScreen({super.key, required this.placeId});

  @override
  State<PlaceScreen> createState() => _PlaceScreenState();
}

class _PlaceScreenState extends State<PlaceScreen> {
  Map<String, dynamic>? _data;
  List? _fields;
  String? _error;
  int? _spaceId;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Map<String, Map<String, dynamic>> _days = const {};
  bool _monthLoading = false;
  String? _monthError;
  String? _openDate;

  /// Chosen sessions, keyed by their start, so a choice survives moving between months.
  final Map<String, Map<String, dynamic>> _picked = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map get _place => (_data?['place'] as Map?) ?? const {};
  Map get _profile => (_data?['profile'] as Map?) ?? const {};
  Map get _category => (_data?['category'] as Map?) ?? const {};
  List get _spaces => (_data?['spaces'] as List?) ?? const [];
  bool get _instant => _profile['instant_booking'] == true;

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.placeId}');
      final data = Map<String, dynamic>.from(res.data as Map);
      List? fields;
      try {
        final cats = await Api().get('/places/categories');
        fields = [...placeKinds(cats.data), ...serviceKindsOf(cats.data), ...appointmentKindsOf(cats.data), ...visitKindsOf(cats.data), ...classKindsOf(cats.data)].where((k) => k['key'] == data['category']?['key']).firstOrNull?['details'] as List?;
      } catch (_) {}
      if (!mounted) return;
      final spaces = (data['spaces'] as List?) ?? const [];
      setState(() {
        _data = data;
        _fields = fields;
        _error = null;
        _spaceId = spaces.isNotEmpty ? int.tryParse('${(spaces.first as Map)['id']}') : null;
      });
      // A service loads its own month (dates, not sessions).
      if (data['service'] == null && data['appointment'] == null && data['visit'] == null && data['class'] == null) _loadMonth();
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: tr('This place could not be loaded.')));
    }
  }

  Future<void> _loadMonth() async {
    setState(() {
      _monthLoading = true;
      _monthError = null;
    });
    final month = _month;
    try {
      final res = await Api().get('/places/${widget.placeId}/calendar', params: {'month': ym(month), 'sub_court_id': ?_spaceId});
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
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _openDate = null;
    });
    _loadMonth();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(),
        body: LoadError(message: _error!, onRetry: _load),
      );
    }
    if (_data == null) return const Scaffold(body: AppLoader());
    // A home service books like an appointment, by arrival window at the customer's address.
    // A class business shows its batches to join.
    if (_data!['class'] != null) return ClassPlaceView(placeId: widget.placeId, data: _data!, fields: _fields, onChanged: _load);
    if (_data!['appointment'] != null || _data!['visit'] != null) return AppointmentView(placeId: widget.placeId, data: _data!, fields: _fields);
    if (_data!['service'] != null) return ServiceView(placeId: widget.placeId, data: _data!, fields: _fields);
    final brand = context.brand;
    final image = '${_place['image_url'] ?? ''}';
    final facts = placeFacts({
      'capacity': _profile['capacity'],
      'details': _profile['details'],
      'category': _category['key'],
    }, capacityLabel: _category['capacity_label']);
    final details = detailLines(_profile['details'], _fields);
    final terms = termsLine(_profile);
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 200,
            backgroundColor: Colors.white,
            flexibleSpace: FlexibleSpaceBar(
              background: image.isNotEmpty
                  ? Image.network(image, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())
                  : DecoratedBox(
                      decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.12)),
                      child: Icon(Icons.celebration_outlined, size: 56, color: brand.primary.withValues(alpha: 0.5)),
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
                  if (facts.isNotEmpty) ...[const SizedBox(height: 10), Text(facts, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))],
                  if (terms.isNotEmpty) ...[const SizedBox(height: 4), Text(terms, style: const TextStyle(color: AppColors.textSecondary))],
                  if ('${_place['description'] ?? ''}'.trim().isNotEmpty) ...[const SizedBox(height: 10), Text('${_place['description']}')],
                  VenueContact(court: Map<String, dynamic>.from(_place)),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(tr('What it has'), style: AppFonts.display(fontSize: 18, color: brand.ink)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final d in details)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.playerBorder),
                            ),
                            child: Text(d, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(tr('Pick your dates'), style: AppFonts.display(fontSize: 18, color: brand.ink)),
                  const SizedBox(height: 2),
                  Text(
                    _instant
                        ? tr('Tap a date, choose sessions, then book or ask the place first.')
                        : tr('Tap a date and choose sessions. The place replies with its price.'),
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                  if (_spaces.length > 1) ...[
                    SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final s in _spaces.whereType<Map>())
                          ChoiceChip(
                            label: Text('${s['name']}'),
                            selected: '$_spaceId' == '${s['id']}',
                            onSelected: (_) {
                              setState(() {
                                _spaceId = int.tryParse('${s['id']}');
                                _picked.clear();
                                _openDate = null;
                              });
                              _loadMonth();
                            },
                          ),
                      ],
                    ),
                  ],
                  SizedBox(height: 8),
                  _calendar(),
                  if (_openDate != null) _sessionsOf(_openDate!),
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
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              _legend(AppColors.secondary, tr('All free')),
              _legend(AppColors.accentDark, tr('Some free')),
              _legend(AppColors.textMuted, tr('Booked')),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.star_rounded, size: 14, color: AppColors.accentDark),
                  SizedBox(width: 4),
                  Text(tr('Special day'), style: TextStyle(fontSize: 12)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legend(Color c, String label) => Row(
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
  );

  Widget _cell(DateTime d, BrandTokens brand) {
    final key = ymd(d);
    final day = _days[key];
    final state = dayState(day);
    final open = _openDate == key;
    final pickedHere = _picked.values.any((s) => '${s['start']}'.startsWith(key));
    final color = switch (state) {
      'free' => AppColors.secondary,
      'some' => AppColors.accentDark,
      'full' => AppColors.textMuted,
      _ => null,
    };
    final enabled = state == 'free' || state == 'some';
    final label = dayLabel(day);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: enabled,
        label:
            '${trDay(d)}, ${switch (state) {
              'free' => 'all sessions free',
              'some' => 'some sessions free',
              'full' => 'booked',
              _ => 'not open',
            }}${label != null ? ', $label' : ''}',
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled || pickedHere ? () => setState(() => _openDate = open ? null : key) : null,
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: pickedHere ? brand.primary : (open ? brand.primary.withValues(alpha: 0.1) : null),
              borderRadius: BorderRadius.circular(10),
              border: open && !pickedHere ? Border.all(color: brand.primary) : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${d.day}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: pickedHere ? Colors.white : (enabled ? AppColors.playerInk : AppColors.textMuted),
                    decoration: state == 'full' ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (color != null)
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(color: pickedHere ? Colors.white : color, shape: BoxShape.circle),
                      ),
                    if (label != null) Icon(Icons.star_rounded, size: 10, color: pickedHere ? Colors.white : AppColors.accentDark),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sessionsOf(String date) {
    final brand = context.brand;
    final sessions = ((_days[date]?['sessions'] as List?) ?? const []).whereType<Map>().toList();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.playerBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trDay(DateTime.parse(date)), style: AppFonts.display(fontSize: 17, color: brand.ink)),
          if (dayLabel(_days[date]) != null)
            Text(
              dayLabel(_days[date])!,
              style: const TextStyle(color: AppColors.accentDark, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          const SizedBox(height: 6),
          for (final s in sessions)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _picked.containsKey('${s['start']}'),
              onChanged: s['status'] == 'free'
                  ? (on) => setState(() => on == true ? _picked['${s['start']}'] = Map<String, dynamic>.from(s) : _picked.remove('${s['start']}'))
                  : null,
              title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                '${clockRange(DateTime.parse('${s['start']}'.replaceFirst(' ', 'T')), DateTime.parse('${s['end']}'.replaceFirst(' ', 'T')))}'
                '${'${s['end']}'.substring(0, 10) != date ? ' (next day)' : ''}',
              ),
              secondary: s['status'] == 'free'
                  ? Text(rupees(s['price']), style: const TextStyle(fontWeight: FontWeight.w800))
                  : Text(
                      sessionWord('${s['status']}'),
                      style: const TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w700),
                    ),
            ),
        ],
      ),
    );
  }

  Widget _bar() {
    final picked = _picked.values.toList();
    final total = listedTotal(picked);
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
                  Text('${picked.length == 1 ? '1 session' : '${picked.length} sessions'} · ${rupees(total)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(
                    _instant ? tr('Listed price') : tr('The place confirms the price'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            FilledButton(onPressed: _openEnquiry, child: Text(_instant ? tr('Continue') : tr('Send enquiry'))),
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
    final picked = _picked.values.toList()..sort((a, b) => '${a['start']}'.compareTo('${b['start']}'));
    final result = await showAppSheet<String>(
      context: context,
      builder: (_) => _EventSheet(placeId: widget.placeId, sessions: picked, spaceId: _spaceId, instant: _instant, placeName: '${_place['name']}'),
    );
    if (!mounted || result == null) return;
    setState(_picked.clear);
    if (result == 'sent') {
      context.push('/enquiries');
    } else if (result == 'paid') {
      context.go('/bookings');
    }
    _loadMonth();
  }
}

/// The event: what it is, how many guests, a message; then send the enquiry, or pay the
/// advance when the place takes instant bookings. Pops 'sent' or 'paid'.
class _EventSheet extends StatefulWidget {
  const _EventSheet({required this.placeId, required this.sessions, required this.spaceId, required this.instant, required this.placeName});
  final int placeId;
  final List<Map<String, dynamic>> sessions;
  final int? spaceId;
  final bool instant;
  final String placeName;

  @override
  State<_EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends State<_EventSheet> {
  final _event = TextEditingController();
  final _guests = TextEditingController();
  final _message = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _event.dispose();
    _guests.dispose();
    _message.dispose();
    super.dispose();
  }

  ({Map<String, dynamic>? body, String? error}) _body() =>
      enquiryBody(sessions: widget.sessions, eventType: _event.text, guests: _guests.text, message: _message.text, spaceId: widget.spaceId);

  Future<void> _send() async {
    final r = _body();
    if (r.error != null) {
      context.toastError(r.error!);
      return;
    }
    setState(() => _busy = true);
    try {
      await Api().post('/places/${widget.placeId}/enquiries', data: r.body);
      if (!mounted) return;
      context.toastSuccess(tr('Enquiry sent. The place will reply with a price.'));
      Navigator.pop(context, 'sent');
    } catch (e) {
      if (mounted) {
        context.toastError(Api.failureMessage(e, fallback: tr('The enquiry could not be sent.')));
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _pay() async {
    final r = _body();
    if (r.error != null) {
      context.toastError(r.error!);
      return;
    }
    setState(() => _busy = true);
    final body = r.body!..remove('message');
    final result = await PaymentService.processPayment(
      context: context,
      amount: 0,
      type: 'day',
      payload: {'court_id': widget.placeId, ...body},
      summary: [
        widget.placeName,
        ...enquiryLines({
          'sessions': [
            for (final s in widget.sessions) {'date': '${s['start']}'.substring(0, 10), 'name': s['name']},
          ],
        }),
      ],
      eventStart: DateTime.tryParse('${widget.sessions.first['start']}'.replaceFirst(' ', 'T')),
    );
    if (!mounted) return;
    if (result.success) {
      HapticFeedback.heavyImpact();
      context.toastSuccess(tr('Booked. Your advance is paid.'));
      Navigator.pop(context, 'paid');
    } else {
      if (result.error != 'Payment cancelled') context.toastError(result.error ?? tr('Payment did not go through. Nothing was booked.'));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: tr('Your event'),
      subtitle: enquiryLines({
        'sessions': [
          for (final s in widget.sessions) {'date': '${s['start']}'.substring(0, 10), 'name': s['name']},
        ],
      }).join('\n'),
      submitLabel: _busy ? tr('Please wait…') : (widget.instant ? tr('Ask the place first') : tr('Send enquiry')),
      onSubmit: _busy ? null : _send,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [for (final t in eventTypes) ChoiceChip(label: Text(t), selected: _event.text == t, onSelected: (_) => setState(() => _event.text = t))],
        ),
        AppTextField(controller: _event, label: tr('Event'), hint: tr('Wedding, birthday, shoot…'), maxLength: 60, onChanged: (_) => setState(() {})),
        AppTextField(
          controller: _guests,
          label: tr('Guests (optional)'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        AppTextField(controller: _message, label: tr('Message to the place (optional)'), hint: tr('Parking, food, decoration…'), maxLines: 3, maxLength: 500),
        if (widget.instant)
          SizedBox(
            height: 50,
            child: FilledButton(onPressed: _busy ? null : _pay, child: Text(tr('Book and pay advance'))),
          ),
      ],
    );
  }
}
