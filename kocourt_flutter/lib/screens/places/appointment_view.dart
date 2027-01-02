import 'package:flutter/material.dart';
import '../bookings/ko_ticket.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'appointment_logic.dart';
import 'ask_box.dart';
import 'licence_badge.dart';
import 'places_logic.dart' show detailLines, travelLine;
import 'visit_logic.dart';
import 'visit_view.dart';
import 'place_photos.dart';
import 'place_page.dart';
import '../../core/lang.dart';

/// A salon, garage or similar: its hours and menu, then services, a day and a free time.
/// Booking is straight away and paid at the shop. A home service (AC, plumbing, cleaning)
/// uses the same page with arrival windows and the customer's address, paid after the work.
class AppointmentView extends StatefulWidget {
  const AppointmentView({super.key, required this.placeId, required this.data, this.fields, this.again = const [], this.link});
  /// From an AI assistant's confirm link (linkFill): filled in once the page opens.
  final Map<String, dynamic>? link;
  final int placeId;

  /// From Book again: the services of the last visit, chosen at once so only a time is left to tap.
  final List<int> again;
  final Map<String, dynamic> data;
  final List? fields;

  @override
  State<AppointmentView> createState() => _AppointmentViewState();
}

class _AppointmentViewState extends State<AppointmentView> {
  final List<int> _picked = [];
  late DateTime _day;
  Object? _slots;
  bool _loadingTimes = false;
  String? _timesError;
  String? _time;
  int? _hour; // index of the hour shown; null opens one with free times
  int _request = 0;
  /// Salons, garages and clinics by time: a day, then that day's free times; a tap books.
  bool get _quick => !_visit && !_tokens;

  Map get _place => (widget.data['place'] as Map?) ?? const {};
  Map get _category => (widget.data['category'] as Map?) ?? const {};
  /// A home service: windows instead of times, and the address at booking.
  bool get _visit => widget.data['visit'] != null;
  /// A garage: the vehicle is dropped off, and collected when ready.
  bool get _dropOff => !_visit && isDropOff(widget.data['appointment'] as Map?);
  /// A clinic that gives tokens: pick a session; services are optional.
  bool get _tokens => !_visit && isTokenClinic(widget.data['appointment'] as Map?);
  int? _session;
  /// The person the customer wants, or null for anyone free.
  int? _person;
  List<Map<String, dynamic>> get _people => _visit || _tokens ? const [] : peopleOf(widget.data['appointment'] as Map?);
  Map get _appointment => (widget.data['visit'] ?? widget.data['appointment']) as Map? ?? const {};
  List<Map<String, dynamic>> get _menu => menuOf(_appointment);
  final _menuKey = GlobalKey();
  Set<int> get _closed => closedDaysOf(_appointment);

  @override
  void initState() {
    super.initState();
    _day = firstOpenDay(closedDaysOf(widget.data['visit'] ?? widget.data['appointment']));
    // Only one thing on the menu: it is already chosen, so the free times show at once.
    if (!_tokens) _picked.addAll(startPicks(_menu, widget.again, maxServices));
    if (widget.link != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.link!['expired'] == true) {
          context.toastInfo(tr('This link has expired. Pick below.'));
          _loadTimes();
        } else {
          _applyAsk(widget.link!);
        }
      });
    } else if (_tokens || _picked.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadTimes());
    }
  }

  Future<void> _loadTimes() async {
    final request = ++_request;
    if (_picked.isEmpty && !_tokens) {
      setState(() {
        _slots = null;
        _time = null;
      });
      return;
    }
    setState(() {
      _loadingTimes = true;
      _timesError = null;
    });
    try {
      final res = await Api().get(
        _visit ? '/places/${widget.placeId}/windows' : _tokens ? '/places/${widget.placeId}/tokens' : '/places/${widget.placeId}/slots',
        params: {
          'date': bookBody(day: _day, time: '', serviceIds: const [])['date'],
          'services': _picked.join(','),
          if (_person != null) 'person': _person,
        },
      );
      if (!mounted || request != _request) return;
      setState(() {
        _slots = res.data;
        _hour = null;
        final free = _visit ? [for (final w in windowsOf(_slots)) if (w.free) w.from] : freeTimes(_slots);
        if (!free.contains(_time)) _time = null;
        if (_tokens && !tokenSessions(_slots).any((x) => x['no'] == _session && x['state'] == 'open')) _session = null;
        _loadingTimes = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        _timesError = Api.failureMessage(e, fallback: _visit ? tr('The windows could not be loaded.') : tr('The times could not be loaded.'));
        _loadingTimes = false;
      });
    }
  }

  void _toggle(int id) {
    if (!_picked.contains(id) && _picked.length >= maxServices) {
      context.toastError(_visit ? trf('Up to {0} jobs in one visit.', [maxServices]) : trf('Up to {0} services in one booking.', [maxServices]));
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id));
    _loadTimes();
  }

  void _pickDay(DateTime day) {
    setState(() {
      _day = day;
      _time = null;
      _session = null;
    });
    _loadTimes();
  }

  Future<void> _moreDays() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(Duration(days: _tokens ? tokenDaysAhead : daysAhead)),
      selectableDayPredicate: (d) => !closedOn(d, _closed),
      helpText: tr('Which day?'),
    );
    if (picked != null && mounted) _pickDay(picked);
  }

  /// The booking assistant's reply: choose what it understood, load that day's free times, and open the
  /// usual confirm sheet when it found a free time. Whatever it could not tell is left to pick below.
  Future<void> _applyAsk(Map<String, dynamic> reply) async {
    final fill = (reply['prefill'] as Map?) ?? const {};
    final ids = [for (final i in (fill['services'] as List? ?? const [])) if (i is num) i.toInt()];
    final date = DateTime.tryParse('${fill['date'] ?? ''}');
    final at = fill['time'] ?? fill['window'];
    setState(() {
      if (ids.isNotEmpty) _picked..clear()..addAll(ids.take(maxServices));
      if (date != null) _day = date;
      _time = null;
      _hour = null;
    });
    await _loadTimes();
    if (!mounted) return;
    final missing = (reply['missing'] as List? ?? const []).map((m) => '$m').toSet();
    if (at != null && _picked.isNotEmpty && (at == _urgentTime || _freeNow.contains('$at'))) {
      setState(() => _time = '$at');
      return _book();
    }
    context.toastInfo(missing.contains('services')
        ? (_visit ? tr('Pick the jobs you need below.') : tr('Pick the services you want below.'))
        : missing.contains('session')
            ? tr('Pick a session below.')
            : tr('No free time then. Pick one below.'));
  }

  /// The free times (or visit windows) of the loaded day.
  List<String> get _freeNow => _visit ? [for (final w in windowsOf(_slots)) if (w.free) w.from] : freeTimes(_slots);

  Future<void> _book() async {
    if (!context.read<AuthProvider>().isLoggedIn) {
      context.push(Uri(path: '/login', queryParameters: {'return': '1', 'reason': _visit ? tr('Sign in to book your visit') : tr('Sign in to book your appointment')}).toString());
      return;
    }
    if (_visit) return _bookVisit();
    // Fixed now: the sheet rebuilds while it closes, after the choice below is cleared.
    final choice = picked(_menu, _picked);
    final day = _day;
    final session = _tokens ? tokenSessions(_slots).where((x) => x['no'] == _session).firstOrNull : null;
    if (_tokens && session == null) return;
    final time = _tokens ? '' : _time!;
    final id = await showAppSheet<int>(
      context: context,
      builder: (_) => _ConfirmSheet(
        placeId: widget.placeId,
        place: '${_place['name']}',
        day: day,
        time: time,
        serviceIds: [for (final m in choice.items) (m['id'] as num).toInt()],
        services: [for (final m in choice.items) '${m['name']}'].join(', '),
        minutes: choice.minutes,
        total: choice.total,
        dropOff: _dropOff,
        pickup: offersPickup(widget.data['appointment'] as Map?),
        personId: _person,
        withWhom: _people.isEmpty ? null : withWhom(_people, _person),
        session: session,
        prep: prepNotes(choice.items),
      ),
    );
    if (!mounted) return;
    if (id == null) {
      _loadTimes();
      return;
    }
    setState(() {
      _picked.clear();
      _slots = null;
      _time = null;
      _session = null;
    });
    context.push('/appointments/$id');
  }

  Future<void> _bookVisit() async {
    final choice = picked(_menu, _picked);
    final day = _day;
    final urgent = _time == _urgentTime ? urgentOf(_slots) : null;
    final from = urgent != null ? '' : _time!;
    final to = urgent != null ? '' : windowsOf(_slots).firstWhere((w) => w.from == from).to;
    final id = await showAppSheet<int>(
      context: context,
      builder: (_) => VisitConfirmSheet(
        placeId: widget.placeId,
        place: _place,
        day: day,
        from: from,
        to: to,
        serviceIds: [for (final m in choice.items) (m['id'] as num).toInt()],
        services: [for (final m in choice.items) '${m['name']}'].join(', '),
        total: choice.total,
        placeLat: _place['lat'],
        placeLng: _place['lng'],
        areaKm: _appointment['area_km'],
        urgent: urgent,
        repeats: repeatsOffered(_slots),
      ),
    );
    if (!mounted) return;
    if (id == null) {
      _loadTimes();
      return;
    }
    setState(() {
      _picked.clear();
      _slots = null;
      _time = null;
    });
    context.push('/visits/$id');
  }

  @override
  Widget build(BuildContext context) {
    final details = detailLines((widget.data['profile'] as Map?)?['details'], widget.fields);
    final today = _visit ? '' : hoursToday(_appointment);
    final travel = _visit ? travelLine(_appointment['area_km']) : null;
    final menu = _menu;
    final accepting = _place['accepting_bookings'] != false;
    final summary = widget.data['summary'] as Map?;
    final prices = menu.map((m) => num.tryParse('${m['price']}') ?? 0).where((p) => p > 0).toList()..sort();
    void share() => sharePlace('${_place['name']}', '/places/${widget.placeId}');
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: CustomScrollView(
        slivers: [
          PlaceHeroBar(
            contact: _place,
            verified: _place['is_verified'] == true,
            showDirections: !_visit,
            saveId: widget.placeId,
            stats: placeStats(
                    summary,
                    middle: prices.isEmpty ? null : PlaceStat(rupees(prices.first), tr('starting price')),
                  ),
            photos: placePhotos(_place),
            kind: trLabel(_category),
            name: '${_place['name']}',
            place: _visit ? [tr('Comes to your address'), ?travel].join(' · ') : '${_place['location'] ?? ''}',
            onShare: share,
            fallbackIcon: _visit ? visitIcon('${_category['key']}') : appointmentIcon('${_category['key']}'),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (today.isNotEmpty)
                        Text(
                          today,
                          style: TextStyle(fontWeight: FontWeight.w800, color: today.startsWith('Open now') ? AppColors.secondary : AppColors.playerInk),
                        ),
                      // Electricians and health care are listed only once KoCourt has checked their licence.
                      LicenceBadge(licence: _place['licence']),
                      if (details.isNotEmpty) ...[const SizedBox(height: 16), PlaceHighlights(items: details)],
                      const SizedBox(height: 24),
                      if (!accepting || (menu.isEmpty && !_tokens))
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(14)),
                          child: Text(
                            !accepting ? tr('Not taking bookings in the app right now. Call them instead.') : tr('Their menu is not ready yet. Call them to book.'),
                          ),
                        )
                      else
                        Column(
                          key: _menuKey,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (menu.isNotEmpty) ...[
                              AskBox(
                                placeId: widget.placeId,
                                hint: _visit ? tr('e.g. fan repair tomorrow morning') : _tokens ? tr('e.g. tomorrow morning') : tr('e.g. haircut tomorrow evening'),
                                onReply: _applyAsk,
                              ),
                              const SizedBox(height: 20),
                              PlaceHeading(_visit ? tr('Choose jobs') : _tokens ? tr('Services (optional)') : tr('Choose services')),
                              const SizedBox(height: 8),
                              for (final m in menu) _serviceRow(m),
                              const SizedBox(height: 20),
                            ],
                            if (_quick) ...[
                              PlaceHeading(tr('Choose a day')),
                              const SizedBox(height: 8),
                              _dayStrip(),
                              const SizedBox(height: 20),
                              PlaceHeading(_dropOff ? tr('When will you drop it off?') : tr('Choose a time')),
                              if (bookByLine(_slots) != null) Padding(padding: const EdgeInsets.only(top: 4), child: _PrepLine(bookByLine(_slots)!, icon: Icons.schedule_rounded)),
                              const SizedBox(height: 8),
                              _freeGrid(),
                            ] else ...[
                              if (_people.isNotEmpty) ...[
                                PlaceHeading(tr('Who would you like?')),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final p in [null, ..._people])
                                      ChoiceChip(
                                        label: Text(p == null ? tr('Anyone free') : '${p['name']}'),
                                        selected: _person == (p?['id'] as num?)?.toInt(),
                                        onSelected: (_) {
                                          setState(() {
                                            _person = (p?['id'] as num?)?.toInt();
                                            _time = null;
                                          });
                                          _loadTimes();
                                        },
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 20),
                              ],
                              PlaceHeading(tr('Choose a day')),
                              const SizedBox(height: 8),
                              _dayStrip(),
                              const SizedBox(height: 20),
                              PlaceHeading(_visit ? tr('When should they arrive?') : _dropOff ? tr('When will you drop it off?') : _tokens ? tr('Choose a session') : tr('Choose a time')),
                              if (!_visit && !_tokens && bookByLine(_slots) != null) Padding(padding: const EdgeInsets.only(top: 4), child: _PrepLine(bookByLine(_slots)!, icon: Icons.schedule_rounded)),
                              const SizedBox(height: 8),
                              _visit ? _windows() : _tokens ? _tokenSessions() : _times(),
                            ],
                          ],
                        ),
                      const SizedBox(height: 24),
                      PlaceAbout(text: '${_place['description'] ?? ''}'),
                      if (summaryRating(summary) != null) ...[const SizedBox(height: 20), PlaceReviews(summary: summary)],
                      const SizedBox(height: 20),
                      PlaceThingsToKnow(rows: [
                        (Icons.schedule_rounded, _visit ? trf('Works {0}', [hoursLine(_appointment)]) : hoursLine(_appointment), ''),
                        _visit
                            ? (Icons.payments_outlined, tr('Pay after the work'), tr('Pick a day and when they should arrive'))
                            : _tokens
                            ? (Icons.payments_outlined, tr('Pay at the clinic'), tr('Take a token in the app'))
                            : (Icons.payments_outlined, tr('Pay at the shop'), tr('Book a time in the app')),
                      ]),
                      if (!_visit) ...[const SizedBox(height: 20), PlaceWhere(place: _place)],
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _picked.isNotEmpty || (_tokens && _session != null)
          ? _bar()
          : (!accepting || (menu.isEmpty && !_tokens))
              ? null
              : PlaceBookBar(
                  price: prices.isEmpty ? null : rupees(prices.first),
                  note: _visit ? tr('Pay after the work') : _tokens ? tr('Pay at the clinic') : tr('Pay at the shop'),
                  label: _visit ? tr('Book a visit') : _tokens ? tr('Take a token') : tr('Book a time'),
                  onTap: () {
                    final target = _menuKey.currentContext;
                    if (target != null) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, alignment: 0.05);
                  },
                ),
    );
  }

  Widget _serviceRow(Map<String, dynamic> m) {
    final id = (m['id'] as num).toInt();
    final on = _picked.contains(id);
    final brand = context.brand;
    return Padding(
      padding: EdgeInsets.only(bottom: 8),
      // One item for screen readers: the name, time and price, checked or not.
      child: MergeSemantics(
        child: Material(
          color: on ? brand.primary.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _toggle(id),
            child: Container(
              padding: EdgeInsets.fromLTRB(14, 12, 10, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: on ? brand.primary : AppColors.playerBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${m['name']}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        Text(durationWord(m['minutes']), style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                        if ('${m['prep'] ?? ''}'.isNotEmpty) _PrepLine('${m['prep']}'),
                      ],
                    ),
                  ),
                  Text(rupees(m['price']), style: TextStyle(fontWeight: FontWeight.w800)),
                  Checkbox(value: on, onChanged: (_) => _toggle(id)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dayStrip() {
    final names = [tr('Mon'), tr('Tue'), tr('Wed'), tr('Thu'), tr('Fri'), tr('Sat'), tr('Sun')];
    final brand = context.brand;
    final days = bookingDays(_closed, days: _tokens ? tokenDaysAhead + 1 : 14);
    final inStrip = days.any((d) => DateUtils.isSameDay(d.day, _day));
    return SizedBox(
      height: 76,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final d in days)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Semantics(
                button: true,
                selected: DateUtils.isSameDay(d.day, _day),
                label: '${trDay(d.day)}${d.closed ? ', closed' : ''}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: d.closed ? null : () => _pickDay(d.day),
                  child: Container(
                    width: 58,
                    decoration: BoxDecoration(
                      color: DateUtils.isSameDay(d.day, _day) ? brand.primary : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: DateUtils.isSameDay(d.day, _day) ? brand.primary : AppColors.playerBorder),
                    ),
                    child: ExcludeSemantics(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            names[d.day.weekday - 1],
                            style: TextStyle(fontSize: 12, color: DateUtils.isSameDay(d.day, _day) ? Colors.white : AppColors.textSecondary),
                          ),
                          Text(
                            '${d.day.day}',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: DateUtils.isSameDay(d.day, _day) ? Colors.white : (d.closed ? AppColors.textDisabled : AppColors.playerInk),
                            ),
                          ),
                          if (d.closed) Text(tr('Closed'), style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OutlinedButton.icon(
              onPressed: _moreDays,
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: Text(inStrip ? tr('Later') : trDay(_day)),
            ),
          ),
        ],
      ),
    );
  }

  /// A token clinic's sessions on the day: name and hours, the next token and its estimate, how many left.
  Widget _tokenSessions() {
    const note = TextStyle(color: AppColors.textSecondary);
    if (_loadingTimes && _slots == null) return const LinearProgressIndicator();
    if (_timesError != null) return LoadError(message: _timesError!, onRetry: _loadTimes);
    final sessions = tokenSessions(_slots);
    if (sessions.isEmpty) return Text(tr('No sessions on this day.'), style: note);
    final brand = context.brand;
    return Column(
      children: [
        for (final x in sessions)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: _session == x['no'] ? brand.primary.withValues(alpha: 0.08) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: x['state'] != 'open'
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() => _session = (x['no'] as num).toInt());
                        _book();
                      },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _session == x['no'] ? brand.primary : AppColors.playerBorder, width: _session == x['no'] ? 2 : 1),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${x['name']} · ${clockRange('${x['start']}', '${x['end']}')}',
                                style: TextStyle(fontWeight: FontWeight.w800, color: x['state'] == 'open' ? AppColors.playerInk : AppColors.textSecondary)),
                            const SizedBox(height: 2),
                            Text(tokenSessionLine(x), style: TextStyle(fontSize: 13, color: x['state'] == 'open' ? AppColors.secondary : AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      if (_session == x['no']) Icon(Icons.check_circle_rounded, color: brand.primary),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Text(tr('Your estimated time moves with the queue. We tell you when 3 patients are ahead of you.'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }

  /// Only the free times of the chosen day, by morning, afternoon and evening; a tap books.
  Widget _freeGrid() {
    const note = TextStyle(color: AppColors.textSecondary);
    if (_picked.isEmpty) return Text(tr('Choose a service first, to see the free times.'), style: note);
    if (_loadingTimes && _slots == null) return const LinearProgressIndicator();
    if (_timesError != null) return LoadError(message: _timesError!, onRetry: _loadTimes);
    final reason = noTimesReason(_slots);
    if (reason != null) return Text(reason, style: note);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, times) in timeGroups(freeTimes(_slots))) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          ),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.1,
            children: [
              for (final t in times)
                _TimeCell(
                  label: clock(t),
                  free: true,
                  selected: _time == t,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _time = t);
                    _book();
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _times() {
    const note = TextStyle(color: AppColors.textSecondary);
    if (_picked.isEmpty) return Text(tr('Choose a service first, to see the free times.'), style: note);
    if (_loadingTimes && _slots == null) return const LinearProgressIndicator();
    if (_timesError != null) return LoadError(message: _timesError!, onRetry: _loadTimes);
    final reason = noTimesReason(_slots);
    if (reason != null) return Text(reason, style: note);
    final hours = slotHours(_slots);
    if (hours.isEmpty) return const SizedBox.shrink();
    final shown = (_hour ?? openHour(hours, _time)).clamp(0, hours.length - 1);
    final quarters = hours[shown].times;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Row 1: the hours, swiped sideways. Row 2: that hour's 15-minute times.
        SizedBox(
          height: 58,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: hours.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => _HourTab(
              label: clock('${hours[i].hour}:00'),
              free: hours[i].free,
              selected: i == shown,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _hour = i);
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: i < quarters.length
                    ? _TimeCell(
                        label: clock(quarters[i].time),
                        free: quarters[i].free,
                        selected: _time == quarters[i].time,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _time = quarters[i].time);
                          _book();
                        },
                      )
                    : const SizedBox(height: 40),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const _Key(color: Colors.white, border: true),
            const SizedBox(width: 6),
            Text(tr('Free'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(width: 16),
            const _Key(color: Color(0xFFF1F1F4)),
            const SizedBox(width: 6),
            Text(tr('Taken'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      ],
    );
  }

  Widget _windows() {
    const note = TextStyle(color: AppColors.textSecondary);
    if (_picked.isEmpty) return Text(tr('Choose a job first, to see when they can come.'), style: note);
    if (_loadingTimes && _slots == null) return const LinearProgressIndicator();
    if (_timesError != null) return LoadError(message: _timesError!, onRetry: _loadTimes);
    final urgent = urgentOf(_slots);
    final reason = noWindowsReason(_slots);
    final windows = urgent != null && windowsOf(_slots).isEmpty
        ? Text(tr('No window left today. Try tomorrow.'), style: note)
        : reason != null
        ? Text(reason, style: note)
        : _windowChips();
    if (urgent == null) return windows;
    // Today: as soon as possible, above the windows.
    final on = _time == _urgentTime;
    final free = urgent['free'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: free
              ? () {
                  HapticFeedback.selectionClick();
                  setState(() => _time = _urgentTime);
                  _book();
                }
              : null,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: on ? AppColors.amber.withValues(alpha: 0.18) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? AppColors.amber : AppColors.playerBorder, width: on ? 2 : 1),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, color: free ? AppColors.textPrimary : AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Urgent'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(free ? urgentLine(urgent) : tr('Everyone is busy right now. Choose a window.'), style: const TextStyle(fontSize: 13)),
                      if (free && urgentFeeLine(urgent).isNotEmpty) Text(urgentFeeLine(urgent), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                if (on) const Icon(Icons.check_circle_rounded),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        windows,
      ],
    );
  }

  /// Stands for "as soon as possible" in _time.
  static const _urgentTime = 'urgent';

  Widget _windowChips() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final w in windowsOf(_slots))
          ChoiceChip(
            label: Text(w.free ? clockRange(w.from, w.to) : '${clockRange(w.from, w.to)} · full'),
            selected: _time == w.from,
            onSelected: w.free
                ? (_) {
                    HapticFeedback.selectionClick();
                    setState(() => _time = w.from);
                    _book();
                  }
                : null,
          ),
      ],
    );
  }

  Widget _bar() {
    final choice = picked(_menu, _picked);
    final window = _visit && _time != null ? windowsOf(_slots).where((w) => w.from == _time).firstOrNull : null;
    final urgent = _visit && _time == _urgentTime ? urgentOf(_slots) : null;
    final session = _tokens ? tokenSessions(_slots).where((x) => x['no'] == _session).firstOrNull : null;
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
                  Text(
                    _tokens ? (session == null ? tr('Choose a session') : '${trf('Token {0}', ['${session['next_token']}'])} · ${session['name']}') : _visit ? rupees(choice.total) : '${rupees(choice.total)} · ${durationWord(choice.minutes)}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (_tokens)
                    Text(session == null ? '' : '${trDay(_day)}, ${trf('about {0}', [clock(DateTime.parse('${session['next_time']}'.replaceFirst(' ', 'T')))])}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))
                  else
                  Text(
                    _time == null
                        ? (_visit ? tr('Now choose when they arrive') : tr('Now choose a time'))
                        : urgent != null
                        ? tr('Today, as soon as possible')
                        : (window != null
                            ? '${trDay(_day)}, ${clockRange(window.from, window.to)}'
                            : _dropOff
                                ? '${trDay(_day)}, ${trf('drop off {0}', [clock(_time)])} · ${trf('ready by about {0}', [readyAbout(_time!, choice.minutes)])}'
                                : '${trDay(_day)}, ${clock(_time)}'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
            FilledButton(onPressed: (_tokens ? session == null : _time == null) ? null : _book, child: Text(_tokens ? tr('Take token') : tr('Book'))),
          ],
        ),
      ),
    );
  }
}

/// The last look before booking: what, when, the total to pay at the shop, and a note.
/// Pops the new appointment's id.
class _ConfirmSheet extends StatefulWidget {
  const _ConfirmSheet({
    required this.placeId,
    required this.place,
    required this.day,
    required this.time,
    required this.serviceIds,
    required this.services,
    required this.minutes,
    required this.total,
    this.dropOff = false,
    this.pickup = false,
    this.session,
    this.personId,
    this.withWhom,
    this.prep = const [],
  });
  /// How to get ready for the services picked.
  final List<String> prep;
  /// The person asked for (null: anyone free), and "with Ravi" for the sheet.
  final int? personId;
  final String? withWhom;
  /// A token clinic's session, when taking a token.
  final Map<String, dynamic>? session;
  final bool dropOff;
  final bool pickup;
  final int placeId;
  final String place;
  final DateTime day;
  final String time;
  final List<int> serviceIds;
  final String services;
  final int minutes;
  final num total;

  @override
  State<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends State<_ConfirmSheet> {
  final _note = TextEditingController();
  final _address = TextEditingController();
  bool _busy = false;
  bool _pickMeUp = false;
  bool _dropBack = true;

  @override
  void dispose() {
    _note.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_pickMeUp && _address.text.trim().length < 10) {
      context.toastError(tr('Enter the full pickup address'));
      return;
    }
    setState(() => _busy = true);
    try {
      final res = widget.session != null
          ? await Api().post('/places/${widget.placeId}/tokens',
              data: tokenBody(day: widget.day, session: (widget.session!['no'] as num).toInt(), serviceIds: widget.serviceIds, note: _note.text))
          : await Api().post(
        '/places/${widget.placeId}/appointments',
        data: bookBody(
          day: widget.day,
          time: widget.time,
          serviceIds: widget.serviceIds,
          note: _note.text,
          pickupAddress: _pickMeUp ? _address.text : null,
          dropBack: _dropBack,
          personId: widget.personId,
        ),
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess('${res.data['message'] ?? 'Booked. Pay at the shop.'}');
      Navigator.pop(context, ((res.data['appointment'] as Map?)?['id'] as num?)?.toInt());
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not book. Try another time.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    if (session != null) {
      return FormSheet(
        title: tr('Take this token?'),
        subtitle: '${widget.place}\n${trDay(widget.day)} · ${session['name']} · ${trf('Token {0}', ['${session['next_token']}'])}, ${trf('about {0}', [clock(DateTime.parse('${session['next_time']}'.replaceFirst(' ', 'T')))])}',
        submitLabel: _busy ? tr('Booking…') : tr('Take token'),
        onSubmit: _busy ? null : _send,
        children: [
          if (widget.services.isNotEmpty) Text(widget.services, style: const TextStyle(fontWeight: FontWeight.w700)),
          if (widget.prep.isNotEmpty) _PrepBox(widget.prep),
          Text(widget.total > 0 ? trf('{0} to pay at the clinic. Nothing to pay now.', [rupees(widget.total)]) : tr('Pay the fee at the clinic. Nothing to pay now.'),
              style: const TextStyle(color: AppColors.textSecondary)),
          Text(tr('Come a little before your time. If the doctor runs late, your ticket shows the new time.'), style: const TextStyle(color: AppColors.textSecondary)),
          AppTextField(controller: _note, label: tr('Note for the doctor (optional)'), hint: tr('What is the problem?'), maxLength: 300, maxLines: 2),
        ],
      );
    }
    return FormSheet(
      title: widget.dropOff ? tr('Book this drop-off?') : tr('Book this time?'),
      subtitle: widget.dropOff
          ? '${widget.place}\n${trDay(widget.day)}, ${trf('drop off {0}', [clock(widget.time)])} · ${trf('ready by about {0}', [readyAbout(widget.time, widget.minutes)])}'
          : '${widget.place}\n${trDay(widget.day)}, ${clock(widget.time)} · ${durationWord(widget.minutes)}${widget.withWhom == null ? '' : ' · ${widget.withWhom}'}',
      submitLabel: _busy ? tr('Booking…') : widget.dropOff ? tr('Book drop-off') : tr('Book appointment'),
      onSubmit: _busy ? null : _send,
      children: [
        Text(widget.services, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(trf('{0} to pay at the shop. Nothing to pay now.', [rupees(widget.total)]), style: const TextStyle(color: AppColors.textSecondary)),
        if (widget.prep.isNotEmpty) _PrepBox(widget.prep),
        if (widget.dropOff) Text(tr('The shop tells you when it will be ready, and again when it is.'), style: const TextStyle(color: AppColors.textSecondary)),
        if (widget.pickup) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _pickMeUp,
            onChanged: (v) => setState(() => _pickMeUp = v),
            title: Text(tr('Pick it up from me'), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(tr('Any pickup charge is paid at the shop.')),
          ),
          if (_pickMeUp) ...[
            AppTextField(controller: _address, label: tr('Pickup address'), hint: tr('Door number, street, area'), maxLength: 300, maxLines: 2),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _dropBack,
              onChanged: (v) => setState(() => _dropBack = v ?? false),
              title: Text(tr('Bring it back when it is ready')),
            ),
          ],
        ],
        AppTextField(controller: _note, label: tr('Note for them (optional)'), hint: tr('Vehicle number, the style you want…'), maxLength: 300, maxLines: 2),
        Text(tr('Plans change? Cancel from Bookings, so the time goes to someone else.'), style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }
}

/// One appointment: when, where, what, the total to pay there; directions, call, cancel.
class AppointmentScreen extends StatefulWidget {
  const AppointmentScreen({super.key, required this.appointmentId});
  final int appointmentId;

  @override
  State<AppointmentScreen> createState() => _AppointmentScreenState();
}

class _AppointmentScreenState extends State<AppointmentScreen> {
  Map<String, dynamic>? _a;
  String? _error;
  bool _busy = false;
  (String?, String?) _pass = (null, null);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/appointments/${widget.appointmentId}');
      if (!mounted) return;
      setState(() {
        _a = Map<String, dynamic>.from(res.data['appointment'] as Map);
        _error = null;
      });
      if (_a?['status'] == 'confirmed') {
        final pass = await loadPass(widget.appointmentId);
        if (mounted) setState(() => _pass = pass);
      }
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: tr('This appointment could not be loaded.')));
    }
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Cancel this appointment?')),
        content: Text(tr('The shop is told, and the time goes to someone else. Nothing was paid, so there is nothing to refund.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Keep it'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Cancel it'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await Api().post('/appointments/${widget.appointmentId}/cancel', data: const {});
      if (!mounted) return;
      context.toastSuccess('${res.data['message'] ?? 'Appointment cancelled.'}');
      setState(() {
        _a = Map<String, dynamic>.from(res.data['appointment'] as Map);
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not cancel it.')));
      setState(() => _busy = false);
    }
  }

  Widget _ticket(Map<String, dynamic> a) {
    final start = ticketTime(a['start']);
    final end = ticketTime(a['end']);
    final now = DateTime.now();
    final live = ticketLive('${a['status']}', end, now) && a['status'] == 'confirmed';
    return KoTicket(
      name: '${a['place'] ?? ''}',
      photo: '${a['photo'] ?? ''}',
      kind: '${a['kind'] ?? ''}',
      area: '${a['location'] ?? ''}',
      badge: ticketBadge('${a['status']}', start, end, now),
      dimmed: !live,
      facts: [
        if (start != null) TicketFact(ticketWeekday(start), ticketDate(start)),
        if (a['token'] is Map) ...[
          TicketFact(tr('Token'), '${(a['token'] as Map)['no']}'),
          TicketFact(tr('About'), clock(ticketTime((a['token'] as Map)['estimate']) ?? start ?? DateTime.now())),
        ],
        if (start != null && a['dropoff'] == true) TicketFact(tr('Drop off'), clock(start)),
        if (a['dropoff'] == true && readyLine(a).isNotEmpty) TicketFact(tr('Ready'), readyLine(a)),
        if (start != null && a['dropoff'] != true && a['token'] == null) TicketFact(tr('Time'), ticketTimeRange(start, end)),
        if (a['person'] is Map) TicketFact(tr('With'), '${(a['person'] as Map)['name']}'),
        TicketFact(tr('To pay'), a['token'] is Map && (num.tryParse('${a['total']}') ?? 0) == 0 ? tr('At the clinic') : rupees(a['total'])),
      ],
      qrPayload: live ? _pass.$1 : null,
      code: live ? _pass.$2 : null,
      noQr: live ? trf('Show booking #{0} at the desk', [a['id']]) : null,
      footer: ['#${a['id']}', a['token'] is Map ? tr('Pay at the clinic') : tr('Pay at the shop'), if (live && _pass.$1 != null) tr('show this at the desk')].join(' · '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final start = a == null ? null : ticketTime(a['start']);
    final end = a == null ? null : ticketTime(a['end']);
    final live = a != null && a['status'] == 'confirmed' && ticketLive('${a['status']}', end, DateTime.now());
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(title: Text(tr('Your ticket')), backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : a == null
          ? const AppLoader()
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                _ticket(a),
                if (a['status'] == 'confirmed' && prepNotes(a['items'] is List ? a['items'] as List : const []).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _PrepBox(prepNotes(a['items'] as List)),
                ],
                const SizedBox(height: 16),
                TicketActions(actions: [
                  if (live && start != null)
                    (Icons.event_available_rounded, tr('Calendar'),
                        () => openCalendar(context, calendarLink(title: '${a['place'] ?? ''}', start: start, end: end, where: '${a['location'] ?? ''}', details: '${a['services'] ?? ''}'))),
                  if (live && a['token'] is Map) (Icons.refresh_rounded, tr('Refresh'), _load),
                  if ('${a['contact_phone'] ?? ''}'.trim().isNotEmpty) (Icons.call_rounded, tr('Call'), () => callPlace(context, '${a['contact_phone']}')),
                  (Icons.near_me_rounded, tr('Directions'), () => openDirections(context, lat: a['lat'], lng: a['lng'], query: '${a['place'] ?? ''} ${a['location'] ?? ''}')),
                  if (a['place_id'] != null) (Icons.storefront_rounded, tr('Shop page'), () => context.push('/places/${a['place_id']}')),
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
                      _StateBadge(state: appointmentState(a)),
                      const SizedBox(height: 12),
                      if (a['token'] is Map && a['status'] == 'confirmed') ...[
                        Text('${(a['token'] as Map)['session'] ?? ''} · ${tokenQueueLine(a['token'] as Map)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 10),
                      ],
                      for (final i in (a['items'] as List? ?? const []))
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
                      if (a['token'] == null || (num.tryParse('${a['total']}') ?? 0) > 0)
                      Row(
                        children: [
                          Expanded(
                            child: Text(a['status'] == 'cancelled' ? tr('Total') : a['token'] is Map ? tr('To pay at the clinic') : tr('To pay at the shop'), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          Text(rupees(a['total']), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ],
                      ),
                      if ('${a['note'] ?? ''}'.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(trf('Your note: {0}', [a['note']]), style: const TextStyle(color: AppColors.textSecondary)),
                      ],
                      if (a['pickup'] is Map) ...[
                        const SizedBox(height: 10),
                        Text(trf('Pickup from {0}', [(a['pickup'] as Map)['address']]), style: const TextStyle(color: AppColors.textSecondary)),
                        if ((a['pickup'] as Map)['drop'] == true) Text(tr('Brought back when ready'), style: const TextStyle(color: AppColors.textSecondary)),
                      ],
                      if ('${a['cancel_reason'] ?? ''}'.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(trf('Reason: {0}', [a['cancel_reason']]), style: const TextStyle(color: AppColors.textSecondary)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                if (a['can_cancel'] == true)
                  OutlinedButton(
                    onPressed: _busy ? null : _cancel,
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
                    child: Text(_busy ? tr('Cancelling…') : tr('Cancel appointment')),
                  ),
                if (a['status'] != 'confirmed' && a['place_id'] != null)
                  FilledButton(onPressed: () => context.push(bookAgainLink(a)), child: Text(tr('Book again'))),
              ],
            ),
    );
  }
}

class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    // The state arrives in the chosen language, so compare it with the same words.
    bool isOneOf(List<String> english) => english.map(tr).contains(state);
    final color = isOneOf(['Cancelled', 'Missed'])
        ? AppColors.error
        : isOneOf(['Booked', 'Checked in', 'Dropped off', 'Ready to collect', 'Done'])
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

/// An appointment in Bookings: when, where, what; tapping opens it.
class AppointmentCard extends StatelessWidget {
  const AppointmentCard({super.key, required this.booking});
  final Map<String, dynamic> booking;

  @override
  Widget build(BuildContext context) {
    final a = appointmentFromBooking(booking);
    final state = appointmentState(a);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => context.push('/appointments/${a['id']}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: context.brand.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.content_cut_rounded, color: context.brand.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${a['place'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text(appointmentWhen(a), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                      Text(appointmentLine(a), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
                _StateBadge(state: state),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One hour, with how many of its times are still free; a full hour is greyed.
class _HourTab extends StatelessWidget {
  const _HourTab({required this.label, required this.free, required this.selected, required this.onTap});
  final String label;
  final int free;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final full = free == 0;
    final fill = selected ? AppColors.primary : (full ? const Color(0xFFF1F1F4) : Colors.white);
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, ${full ? tr('Full') : trf('{0} free', [free])}',
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 74,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? AppColors.primary : (full ? const Color(0xFFF1F1F4) : const Color(0xFFE3DCCD))),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : (full ? AppColors.textMuted : AppColors.textPrimary),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  full ? tr('Full') : trf('{0} free', [free]),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white.withValues(alpha: 0.85) : (full ? AppColors.textMuted : AppColors.secondary),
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

/// One start time: free (tap to choose), chosen (navy), or taken (grey, crossed out).
class _TimeCell extends StatelessWidget {
  const _TimeCell({required this.label, required this.free, required this.selected, required this.onTap});
  final String label;
  final bool free;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = selected ? AppColors.primary : (free ? Colors.white : const Color(0xFFF1F1F4));
    final ink = selected ? Colors.white : (free ? AppColors.textPrimary : AppColors.textMuted);
    return Semantics(
      button: free,
      selected: selected,
      enabled: free,
      label: free ? label : '$label, ${tr('Taken')}',
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: free ? onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? AppColors.primary : (free ? const Color(0xFFE3DCCD) : const Color(0xFFF1F1F4))),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: ink,
                    decoration: free ? null : TextDecoration.lineThrough,
                    decorationColor: AppColors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, this.border = false});
  final Color color;
  final bool border;

  @override
  Widget build(BuildContext context) => Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
          border: border ? Border.all(color: const Color(0xFFE3DCCD)) : null,
        ),
      );
}

/// A short "how to get ready" line under a service, or "book by" above the times.
class _PrepLine extends StatelessWidget {
  const _PrepLine(this.text, {this.icon = Icons.info_outline_rounded});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 14, color: AppColors.textSecondary)),
        const SizedBox(width: 4),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.textPrimary))),
      ],
    ),
  );
}

/// "How to get ready" on the confirm sheet and the ticket.
class _PrepBox extends StatelessWidget {
  const _PrepBox(this.notes);
  final List<String> notes;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('How to get ready'), style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        for (final n in notes) Text(n),
      ],
    ),
  );
}

