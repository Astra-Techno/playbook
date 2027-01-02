import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'appointment_logic.dart' show appointmentKindsOf;
import 'visit_logic.dart' show visitKindsOf;
import 'class_logic.dart' show classKindsOf;
import 'class_view.dart' show ClassPlaceView;
import 'appointment_view.dart';
import 'places_logic.dart';
import 'service_view.dart';
import 'place_photos.dart';
import 'place_page.dart';
import '../home/home_logic.dart' show clockLabel;
import '../../core/lang.dart';

/// A hall, farm house or studio: what it offers, how to reach it, and a month of sessions.
/// The player picks sessions and sends an enquiry, or books and pays the advance when the
/// place takes instant bookings.
class PlaceScreen extends StatefulWidget {
  final int placeId;

  /// From Book again: the services or jobs of the last visit, already chosen.
  final List<int> again;
  /// From an AI assistant's confirm link: its choices, filled in (linkFill), or {expired: true}.
  final Map<String, dynamic>? link;
  const PlaceScreen({super.key, required this.placeId, this.again = const [], this.link});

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

  /// This month and next, for the coming-dates strip; the calendar keeps its own month.
  Map<String, Map<String, dynamic>> _soon = const {};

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
      if (data['service'] == null && data['appointment'] == null && data['visit'] == null && data['class'] == null) {
        _loadMonth();
        _loadSoon();
      }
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

  Future<void> _loadSoon() async {
    final now = DateTime.now();
    final soon = <String, Map<String, dynamic>>{};
    for (final m in [DateTime(now.year, now.month), DateTime(now.year, now.month + 1)]) {
      try {
        final res = await Api().get('/places/${widget.placeId}/calendar', params: {'month': ym(m), 'sub_court_id': ?_spaceId});
        soon.addAll(calendarDays(res.data));
      } catch (_) {
        // The strip is a shortcut; the calendar below says what went wrong.
      }
    }
    if (mounted) setState(() => _soon = soon);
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
    if (_data == null) return const Scaffold(body: AppLoader.page());
    // A home service books like an appointment, by arrival window at the customer's address.
    // A class business shows its batches to join.
    if (_data!['class'] != null) return ClassPlaceView(placeId: widget.placeId, data: _data!, fields: _fields, onChanged: _load);
    if (_data!['appointment'] != null || _data!['visit'] != null) return AppointmentView(placeId: widget.placeId, data: _data!, fields: _fields, again: widget.again, link: widget.link);
    if (_data!['service'] != null) return ServiceView(placeId: widget.placeId, data: _data!, fields: _fields, link: widget.link);
    final facts = placeFacts({
      'capacity': null,
      'details': _profile['details'],
      'category': _category['key'],
    });
    final details = detailLines(_profile['details'], _fields);
    // The owner's own list says more ("Fully air-conditioned"); the short facts stand in when it is empty.
    final highlights = details.isNotEmpty ? details : facts.split(' · ').where((f) => f.isNotEmpty).toList();
    final summary = _data!['summary'] as Map?;
    final sessions = ((_data!['sessions'] as List?) ?? const []).whereType<Map>().toList();
    final prices = sessions.map((s) => num.tryParse('${s['price']}') ?? 0).where((p) => p > 0).toList()..sort();
    void share() => sharePlace('${_place['name']}', '/places/${widget.placeId}');
    final dates = comingDates(_soon, DateTime.now());
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: CustomScrollView(
        slivers: [
          PlaceHeroBar(
            contact: _place,
            verified: _place['is_verified'] == true,
            saveId: widget.placeId,
            stats: placeStats(summary, middle: capacityStat(_profile['capacity'], _category['capacity_label'])),
            photos: placePhotos(_place),
            kind: trLabel(_category),
            name: '${_place['name']}',
            place: '${_place['location'] ?? ''}',
            onShare: share,
            fallbackIcon: Icons.celebration_outlined,
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: PlaceHighlights(items: highlights),
                ),
                if (dates.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                    child: PlaceHeading(tr('Coming dates'), action: tr('Full calendar'), onAction: _toCalendar),
                  ),
                  PlaceDateStrip(
                    dates: dates,
                    onPick: (d) {
                      final when = DateTime.parse(d);
                      final month = DateTime(when.year, when.month);
                      setState(() => _openDate = d);
                      if (month != _month) {
                        setState(() => _month = month);
                        _loadMonth();
                      }
                      _toCalendar();
                    },
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    key: _calendarKey,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlaceHeading(tr('Pick your dates')),
                      const SizedBox(height: 2),
                      Text(
                        _instant
                            ? tr('Tap a date, choose sessions, then book or ask the place first.')
                            : tr('Tap a date and choose sessions. The place replies with its price.'),
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                      ),
                      if (_spaces.length > 1) ...[
                        const SizedBox(height: 10),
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
                                  _loadSoon();
                                },
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      _calendar(),
                      if (_openDate != null) _sessionsOf(_openDate!),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlaceAbout(text: '${_place['description'] ?? ''}'),
                      if (summaryRating(summary) != null) ...[const SizedBox(height: 20), PlaceReviews(summary: summary)],
                      const SizedBox(height: 20),
                      PlaceThingsToKnow(rows: [
                        if (termsLine(_profile).isNotEmpty) (Icons.currency_rupee_rounded, termsLine(_profile), ''),
                        _instant
                            ? (Icons.bolt_rounded, tr('Book online right away'), tr('Or ask the place first'))
                            : (Icons.mail_outline_rounded, tr('Send an enquiry first'), tr('The place replies with its price')),
                        if (sessions.isNotEmpty)
                          (
                            Icons.schedule_rounded,
                            tr('Sessions'),
                            <String>{for (final s in sessions.where((s) => s['sub_court_id'] == null || '${s['sub_court_id']}' == '$_spaceId')) '${s['name']} ${clockLabel(s['start_time'])}–${clockLabel(s['end_time'])}'}.join(' · '),
                          ),
                      ]),
                      const SizedBox(height: 20),
                      PlaceWhere(place: _place),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _picked.isNotEmpty
          ? _bar()
          : PlaceBookBar(
              price: prices.isEmpty ? null : rupees(prices.first),
              unit: tr('a session'),
              note: _instant ? tr('Book online') : tr('Free to enquire'),
              label: tr('Check dates'),
              onTap: _toCalendar,
            ),
    );
  }

  final _calendarKey = GlobalKey();

  void _toCalendar() {
    final target = _calendarKey.currentContext;
    if (target != null) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, alignment: 0.05);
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
    final pickedHere = _picked.values.any((s) => sessionDate(s) == key);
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
              subtitle: Text(sessionTimes(s)),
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
      builder: (_) => _EventSheet(placeId: widget.placeId, sessions: picked, spaceId: _spaceId, instant: _instant, placeName: '${_place['name']}',
          review: ReviewPlace(
            name: '${_place['name']}',
            kind: '${_category['label'] ?? ''}',
            area: '${_place['location'] ?? ''}',
            photo: placePhotos(_place).firstOrNull,
          )),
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
  const _EventSheet({required this.placeId, required this.sessions, required this.spaceId, required this.instant, required this.placeName, this.review});
  final int placeId;
  final List<Map<String, dynamic>> sessions;
  final int? spaceId;
  final bool instant;
  final String placeName;
  final ReviewPlace? review;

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
            for (final s in widget.sessions) {'date': sessionDate(s), 'name': s['name']},
          ],
        }),
      ],
      eventStart: DateTime.tryParse('${widget.sessions.first['start']}'.replaceFirst(' ', 'T')),
      place: widget.review,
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
          for (final s in widget.sessions) {'date': sessionDate(s), 'name': s['name']},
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
