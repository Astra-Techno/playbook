import 'package:flutter/material.dart';
import '../bookings/ko_ticket.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'class_logic.dart';
import 'places_logic.dart' show detailLines;
import 'place_photos.dart';
import 'place_page.dart';
import '../../core/lang.dart';

/// A class business's page: what it teaches, Call and Directions, and its batches, each with
/// its days, time, fee and seats left, and Join.
class ClassPlaceView extends StatelessWidget {
  const ClassPlaceView({super.key, required this.placeId, required this.data, this.fields, this.onChanged});
  final int placeId;

  /// Reloads the page, so seats left are right after a join.
  final VoidCallback? onChanged;
  final Map<String, dynamic> data;
  final List? fields;

  Map<String, dynamic> get _place => Map<String, dynamic>.from(data['place'] as Map? ?? const {});
  Map get _category => data['category'] is Map ? data['category'] as Map : const {};

  Future<void> _join(BuildContext context, Map<String, dynamic> batch) async {
    if (!context.read<AuthProvider>().isLoggedIn) {
      context.push('/login');
      return;
    }
    final id = await showAppSheet<int>(
      context: context,
      builder: (_) => JoinBatchSheet(batch: batch, place: '${_place['name'] ?? ''}'),
    );
    if (id == null || !context.mounted) return;
    onChanged?.call();
    context.push('/classes/$id');
  }

  Future<void> _trial(BuildContext context, Map<String, dynamic> batch) async {
    if (!context.read<AuthProvider>().isLoggedIn) {
      context.push('/login');
      return;
    }
    final ok = await showAppSheet<bool>(
      context: context,
      builder: (_) => TrialSheet(batch: batch, place: '${_place['name'] ?? ''}'),
    );
    if (ok == true && context.mounted) context.go('/bookings');
  }

  @override
  Widget build(BuildContext context) {
    final place = _place;
    final details = detailLines((data['profile'] as Map?)?['details'], fields);
    final batches = openBatches(data);
    // Only courses (like 15 driving classes): their fee is paid once, not each month.
    final onlyCourses = batches.isNotEmpty && batches.every((b) => b['course'] is Map);
    final accepting = place['accepting_bookings'] != false;
    final summary = data['summary'] as Map?;
    final fees = batches.map((b) => num.tryParse('${b['fee']}') ?? 0).where((f) => f > 0).toList()..sort();
    void share() => sharePlace('${place['name']}', '/places/$placeId');
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: CustomScrollView(
        slivers: [
          PlaceHeroBar(
            contact: place,
            verified: place['is_verified'] == true,
            saveId: placeId,
            stats: placeStats(summary, middle: batches.isEmpty ? null : PlaceStat('${batches.length}', batches.length == 1 ? tr('batch open') : tr('batches open'))),
            photos: placePhotos(place),
            kind: trLabel(_category),
            name: '${place['name']}',
            place: '${place['location'] ?? ''}',
            onShare: share,
            fallbackIcon: classIcon(_category['key']),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlaceHighlights(items: details),
                      if (details.isNotEmpty) const SizedBox(height: 20),
                      PlaceHeading(tr('Batches')),
                      const SizedBox(height: 8),
                      if (!accepting || batches.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(color: AppColors.warningLight, borderRadius: BorderRadius.circular(14)),
                          child: Text(
                            !accepting
                                ? tr('Not taking students in the app right now. Call them instead.')
                                : tr('No batches are taking students right now. Call them to ask.'),
                          ),
                        )
                      else
                        for (final b in batches) _BatchCard(batch: b, onJoin: () => _join(context, b), onTrial: () => _trial(context, b)),
                      const SizedBox(height: 24),
                      PlaceAbout(text: '${place['description'] ?? ''}'),
                      if (summaryRating(summary) != null) ...[const SizedBox(height: 20), PlaceReviews(summary: summary)],
                      const SizedBox(height: 20),
                      PlaceThingsToKnow(rows: [
                        (Icons.payments_outlined, tr('Pay the fee at the class'), onlyCourses ? tr('Once for the course, to the teacher') : tr('Each month, to the teacher')),
                      ]),
                      const SizedBox(height: 20),
                      PlaceWhere(place: place),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: (!accepting || batches.isEmpty)
          ? null
          : Builder(
              builder: (context) => PlaceBookBar(
                price: fees.isEmpty ? null : rupees(fees.first),
                unit: onlyCourses ? tr('for the course') : tr('a month'),
                note: tr('Pay at the class'),
                label: tr('See batches'),
                onTap: () {
                  final c = PrimaryScrollController.maybeOf(context);
                  if (c != null && c.hasClients) c.animateTo(PlaceHeroBar.height - 40, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
                },
              ),
            ),
    );
  }
}

class _BatchCard extends StatelessWidget {
  const _BatchCard({required this.batch, required this.onJoin, this.onTrial});
  final Map<String, dynamic> batch;
  final VoidCallback onJoin;
  final VoidCallback? onTrial;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    final b = batch;
    final full = seatsLeft(b) == tr('Full');
    final next = nextClassLine(b);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.playerBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${b['name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text(
                  '${b['when'] ?? ''}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: brand.ink),
                ),
                Text(batchFacts(b), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                if (next.isNotEmpty) Text(trf('Next class {0}', [next]), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                const SizedBox(height: 4),
                Text(
                  batchFee(b),
                  style: TextStyle(fontWeight: FontWeight.w800, color: brand.primary),
                ),
                if (courseNote(b).isNotEmpty) Text(courseNote(b), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                for (final p in plansOf(b)) Text(planLine(p), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              FilledButton(onPressed: full ? null : onJoin, child: Text(full ? tr('Full') : tr('Join'))),
              if (onTrial != null && trialLine(b).isNotEmpty && trialDays(b).isNotEmpty)
                TextButton(onPressed: onTrial, child: Text(trialLine(b))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Joining a batch: the student's name (the customer's own to start) and age, and when the
/// fee is due. Pops the new student's id.
class JoinBatchSheet extends StatefulWidget {
  const JoinBatchSheet({super.key, required this.batch, required this.place});
  final Map<String, dynamic> batch;
  final String place;

  @override
  State<JoinBatchSheet> createState() => _JoinBatchSheetState();
}

class _JoinBatchSheetState extends State<JoinBatchSheet> {
  late final _student = TextEditingController(text: context.read<AuthProvider>().userName);
  final _age = TextEditingController();
  bool _busy = false;
  int _plan = 1;

  @override
  void dispose() {
    _student.dispose();
    _age.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final r = joinBody(student: _student.text, age: _age.text, plan: _plan);
    if (r.error != null) {
      context.toastError(r.error!);
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await Api().post('/batches/${widget.batch['id']}/join', data: r.body);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess('${res.data['message'] ?? 'Joined.'}');
      Navigator.pop(context, (res.data['student'] as Map?)?['id'] as int?);
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not join the batch.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.batch;
    return FormSheet(
      title: trf('Join {0}', [b['name']]),
      subtitle: '${widget.place} · ${b['when'] ?? ''}',
      submitLabel: _busy ? tr('Joining…') : tr('Join the batch'),
      onSubmit: _busy ? null : _save,
      cancelLabel: tr('Cancel'),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: AppTextField(controller: _student, label: "Student's name", hint: tr('Who will attend'), maxLength: 60),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppTextField(controller: _age, label: tr('Age'), keyboardType: TextInputType.number),
            ),
          ],
        ),
        if (plansOf(b).isNotEmpty) ...[
          Text(tr('Plan'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(label: Text(monthlyFee(b['fee'])), selected: _plan == 1, onSelected: (_) => setState(() => _plan = 1)),
              for (final p in plansOf(b))
                ChoiceChip(
                  label: Text('${trf('{0} months', ['${p['months']}'])} · ${rupees(p['fee'])}'),
                  selected: _plan == p['months'],
                  onSelected: (_) => setState(() => _plan = (p['months'] as num).toInt()),
                ),
            ],
          ),
        ],
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.playerSurface, borderRadius: BorderRadius.circular(12)),
          child: Text(
            _plan > 1 ? planFeeLine(plansOf(b).firstWhere((p) => p['months'] == _plan)) : joinFeeLine(b),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Text(tr('Your seat is held at once. You can leave the batch at any time.'), style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
      ],
    );
  }
}

/// A student's class: the batch, the next class, the fee and when it is due, Call and
/// Directions, and Leave the batch.
class ClassScreen extends StatefulWidget {
  const ClassScreen({super.key, required this.studentId});
  final int studentId;

  @override
  State<ClassScreen> createState() => _ClassScreenState();
}

class _ClassScreenState extends State<ClassScreen> {
  Map<String, dynamic>? _s;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/students/${widget.studentId}');
      if (!mounted) return;
      setState(() {
        _s = Map<String, dynamic>.from(res.data['student'] as Map);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: tr('This class could not be loaded.')));
    }
  }

  Future<void> _leave() async {
    final s = _s!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(trf('Take {0} out of {1}?', [s['student'], s['batch']])),
        content: Text(tr('The class is told, and the seat goes to someone else. Nothing was paid online, so there is nothing to refund.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Stay'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Leave'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await Api().post('/students/${widget.studentId}/leave', data: const {});
      if (!mounted) return;
      context.toastSuccess('${res.data['message'] ?? 'You have left the batch.'}');
      setState(() {
        _s = Map<String, dynamic>.from(res.data['student'] as Map);
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not leave the batch.')));
      setState(() => _busy = false);
    }
  }

  /// Pause a paid membership: from today or tomorrow, for some days; the paid-until day moves on.
  Future<void> _freeze() async {
    final left = (((_s!['freeze'] as Map?)?['left']) as num?)?.toInt() ?? 0;
    final body = await showAppSheet<Map<String, dynamic>>(context: context, builder: (_) => FreezeSheet(left: left));
    if (body == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await Api().post('/students/${widget.studentId}/freeze', data: body);
      if (!mounted) return;
      context.toastSuccess(tr('Frozen.'));
      setState(() {
        _s = Map<String, dynamic>.from(res.data['student'] as Map);
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not freeze it.')));
      setState(() => _busy = false);
    }
  }

  /// A seat in a batch: the next class on the ticket; the teacher marks who came.
  Widget _ticket(Map<String, dynamic> s) {
    final next = s['next'] is Map ? s['next'] as Map : const {};
    final start = ticketTime(next['start']);
    final end = ticketTime(next['end']);
    final active = s['state'] == 'active';
    return KoTicket(
      name: '${s['place'] ?? ''}',
      photo: '${s['photo'] ?? ''}',
      kind: '${s['kind'] ?? ''}',
      area: s['mode'] == 'online' ? tr('Online') : '${s['location'] ?? ''}',
      badge: active ? ticketBadge('confirmed', start, end, DateTime.now()) : (s['state'] == 'finished' ? tr('Course finished') : tr('Left the batch')),
      dimmed: !active,
      facts: [
        if (start != null) TicketFact(trf('Next · {0}', [ticketWeekday(start)]), ticketDate(start)),
        if (start != null) TicketFact(tr('Time'), ticketTimeRange(start, end)),
        if (s['course'] is Map)
          TicketFact(tr('Classes done'), '${(s['course'] as Map)['done']} / ${(s['course'] as Map)['sessions']}')
        else if ((s['plan_months'] as num? ?? 1) > 1)
          TicketFact(tr('Plan'), trf('{0} months', ['${s['plan_months']}']))
        else
          TicketFact(tr('Fee'), monthlyFee(s['fee'])),
      ],
      noQr: '${s['batch']}',
      footer: '${s['when'] ?? ''}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final next = s != null && s['next'] is Map ? ticketTime((s['next'] as Map)['start']) : null;
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(title: Text(tr('Your ticket')), backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : s == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _ticket(s),
                  const SizedBox(height: 16),
                  TicketActions(actions: [
                    if (next != null && s['state'] == 'active')
                      (Icons.event_available_rounded, tr('Calendar'),
                          () => openCalendar(context, calendarLink(title: '${s['batch']} · ${s['place'] ?? ''}', start: next, end: ticketTime((s['next'] as Map)['end']), where: '${s['location'] ?? ''}'))),
                    if ('${s['contact_phone'] ?? ''}'.trim().isNotEmpty) (Icons.call_rounded, tr('Call'), () => callPlace(context, '${s['contact_phone']}')),
                    if (s['mode'] != 'online') (Icons.near_me_rounded, tr('Directions'), () => openDirections(context, lat: s['lat'], lng: s['lng'], query: '${s['place'] ?? ''} ${s['location'] ?? ''}')),
                    if (s['place_id'] != null) (Icons.school_rounded, tr('Their page'), () => context.push('/places/${s['place_id']}')),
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
                        ClassStateBadge(state: classState(s)),
                        const SizedBox(height: 10),
                        Text([s['student'], if (s['age'] != null) '${s['age']} years'].join(' · '), style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Text([s['when'], s['mode'] == 'online' ? tr('Online') : tr('At the class')].join(' · '), style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (nextClassLine(s).isNotEmpty) Text(trf('Next class {0}', [nextClassLine(s)]), style: const TextStyle(color: AppColors.textSecondary)),
                        if (courseProgress(s).isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(courseProgress(s), style: const TextStyle(fontWeight: FontWeight.w800)),
                          if (courseNote(s).isNotEmpty) Text(courseNote(s), style: const TextStyle(color: AppColors.textSecondary)),
                        ],
                        const SizedBox(height: 10),
                        // Once the student has left, there is no fee to show.
                        if (s['state'] == 'active')
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  feeLine(s).isEmpty ? tr('Fee') : feeLine(s),
                                  style: TextStyle(fontWeight: FontWeight.w800, color: s['fee_state'] == 'overdue' ? AppColors.error : AppColors.playerInk),
                                ),
                              ),
                              Text(s['course'] is Map ? batchFee(s) : (s['plan_months'] as num? ?? 1) > 1 ? rupees(payFee(s)) : monthlyFee(s['fee']), style: const TextStyle(fontWeight: FontWeight.w800)),
                            ],
                          ),
                        if (s['state'] == 'active')
                          Text(tr('Pay at the class. They mark it paid.'), style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                        if (frozenLine(s).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(frozenLine(s), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ],
                        if (s['can_freeze'] == true) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _freeze,
                            icon: const Icon(Icons.ac_unit_rounded, size: 18),
                            label: Text(trf('Freeze (up to {0} days)', ['${(s['freeze'] as Map?)?['left'] ?? 0}'])),
                          ),
                        ],
                        if ('${s['reason'] ?? ''}'.trim().isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(trf('Reason: {0}', [s['reason']]), style: const TextStyle(color: AppColors.textSecondary)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (s['can_leave'] == true)
                    OutlinedButton(
                      onPressed: _busy ? null : _leave,
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
                      child: Text(_busy ? tr('Leaving…') : tr('Leave the batch')),
                    )
                  else if (s['place_id'] != null)
                    FilledButton(onPressed: () => context.push('/places/${s['place_id']}'), child: Text(tr('See their batches'))),
                ],
              ),
            ),
    );
  }
}

class ClassStateBadge extends StatelessWidget {
  const ClassStateBadge({super.key, required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    // The state arrives in the chosen language, so compare it with the same words.
    bool isOneOf(List<String> english) => english.map(tr).contains(state);
    final color = isOneOf(['Fee overdue', 'Removed'])
        ? AppColors.error
        : isOneOf(['Fee due'])
            ? AppColors.accentDark
            : isOneOf(['In the batch'])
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

/// A class in Bookings: the batch, the student, the next class or the fee; tapping opens it.
class ClassCard extends StatelessWidget {
  const ClassCard({super.key, required this.student, this.onChanged});
  final Map<String, dynamic> student;

  /// Reloads Bookings after a trial is cancelled.
  final VoidCallback? onChanged;

  Future<void> _trial(BuildContext context) async {
    final cancelled = await showAppSheet<bool>(context: context, builder: (_) => TrialDetailSheet(trial: student));
    if (cancelled == true) onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final s = student;
    final trial = s['trial'] == true;
    final next = nextClassLine(s);
    final fee = trial ? (num.tryParse('${s['fee'] ?? 0}') ?? 0) > 0 ? trf('Trial {0}, pay at the class', [rupees(s['fee'])]) : tr('Free trial') : feeLine(s);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => trial ? _trial(context) : context.push('/classes/${s['id']}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: context.brand.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                  child: Icon(classIcon(s['category']), color: context.brand.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${s['batch']} · ${s['student']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text('${s['place'] ?? ''}', style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                      if (next.isNotEmpty) Text(trial ? next : trf('Next class {0}', [next]), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                      if (fee.isNotEmpty && s['state'] == 'active') Text(fee, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ClassStateBadge(state: trial ? tr('Trial') : classState(s)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Booking a trial day: which class day, and who is coming. Pops true once booked.
class TrialSheet extends StatefulWidget {
  const TrialSheet({super.key, required this.batch, required this.place});
  final Map<String, dynamic> batch;
  final String place;

  @override
  State<TrialSheet> createState() => _TrialSheetState();
}

class _TrialSheetState extends State<TrialSheet> {
  late final _name = TextEditingController(text: context.read<AuthProvider>().userName);
  late final List<DateTime> _days = trialDays(widget.batch);
  late DateTime? _day = _days.isEmpty ? null : _days.first;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final r = trialBody(day: _day, name: _name.text);
    if (r.error != null) {
      context.toastError(r.error!);
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await Api().post('/batches/${widget.batch['id']}/trial', data: r.body);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess('${res.data['message'] ?? 'Trial booked.'}');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not book the trial.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.batch;
    return FormSheet(
      title: trf('Try {0}', [b['name']]),
      subtitle: '${widget.place} · ${trialLine(b)}',
      submitLabel: _busy ? tr('Booking…') : tr('Book the trial'),
      onSubmit: _busy ? null : _save,
      cancelLabel: tr('Cancel'),
      children: [
        Text(tr('Which day?'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final d in _days.take(8)) ChoiceChip(label: Text(trDay(d)), selected: _day == d, onSelected: (_) => setState(() => _day = d)),
          ],
        ),
        Text('${b['when'] ?? ''}', style: const TextStyle(color: AppColors.textSecondary)),
        AppTextField(controller: _name, label: tr('Who is coming'), maxLength: 60),
        Text(tr('One trial per person at each place. Pay at the class, if there is a charge.'), style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
      ],
    );
  }
}

/// A booked trial from Bookings: when, where, Call, and Cancel. Pops true once cancelled.
class TrialDetailSheet extends StatefulWidget {
  const TrialDetailSheet({super.key, required this.trial});
  final Map<String, dynamic> trial;

  @override
  State<TrialDetailSheet> createState() => _TrialDetailSheetState();
}

class _TrialDetailSheetState extends State<TrialDetailSheet> {
  bool _busy = false;

  Future<void> _cancel() async {
    setState(() => _busy = true);
    try {
      await Api().post('/trials/${widget.trial['id']}/cancel', data: const {});
      if (!mounted) return;
      context.toastSuccess(tr('Trial cancelled.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: tr('Could not cancel it.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.trial;
    final fee = num.tryParse('${t['fee'] ?? 0}') ?? 0;
    return FormSheet(
      title: trf('Trial: {0}', [t['batch']]),
      subtitle: '${t['place'] ?? ''}\n${nextClassLine(t)}',
      submitLabel: t['can_cancel'] == true ? (_busy ? tr('Cancelling…') : tr('Cancel the trial')) : tr('Close'),
      onSubmit: _busy ? null : (t['can_cancel'] == true ? _cancel : () => Navigator.pop(context, false)),
      cancelLabel: tr('Keep it'),
      children: [
        Text('${t['student'] ?? t['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(fee > 0 ? trf('Trial {0}, pay at the class', [rupees(fee)]) : tr('Free trial')),
        if ('${t['location'] ?? ''}'.isNotEmpty) Text('${t['location']}', style: const TextStyle(color: AppColors.textSecondary)),
        Wrap(
          spacing: 8,
          children: [
            if ('${t['contact_phone'] ?? ''}'.trim().isNotEmpty) OutlinedButton.icon(onPressed: () => callPlace(context, '${t['contact_phone']}'), icon: const Icon(Icons.call_rounded, size: 18), label: Text(tr('Call'))),
            if (t['place_id'] != null) OutlinedButton.icon(onPressed: () => context.push('/places/${t['place_id']}'), icon: const Icon(Icons.school_rounded, size: 18), label: Text(tr('Their page'))),
          ],
        ),
      ],
    );
  }
}

/// How long to freeze, and from when. Pops the body {from, days}.
class FreezeSheet extends StatefulWidget {
  const FreezeSheet({super.key, required this.left});
  final int left;

  @override
  State<FreezeSheet> createState() => _FreezeSheetState();
}

class _FreezeSheetState extends State<FreezeSheet> {
  late int _days = widget.left < 7 ? widget.left : 7;
  bool _tomorrow = false;

  @override
  Widget build(BuildContext context) {
    final choices = {for (final d in [3, 7, 15, 30, widget.left]) if (d >= 1 && d <= widget.left) d}.toList()..sort();
    return FormSheet(
      title: tr('Freeze your membership?'),
      subtitle: trf('Up to {0} days. Your paid-until day moves on by the days you freeze.', ['${widget.left}']),
      submitLabel: trf('Freeze {0} days', ['$_days']),
      onSubmit: () {
        final now = DateTime.now();
        final r = freezeBody(from: _tomorrow ? now.add(const Duration(days: 1)) : now, days: _days, left: widget.left);
        if (r.error != null) {
          context.toastError(r.error!);
          return;
        }
        Navigator.pop(context, r.body);
      },
      cancelLabel: tr('Cancel'),
      children: [
        Text(tr('From'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(label: Text(tr('Today')), selected: !_tomorrow, onSelected: (_) => setState(() => _tomorrow = false)),
            ChoiceChip(label: Text(tr('Tomorrow')), selected: _tomorrow, onSelected: (_) => setState(() => _tomorrow = true)),
          ],
        ),
        Text(tr('For'), style: const TextStyle(fontWeight: FontWeight.w700)),
        Wrap(
          spacing: 8,
          children: [
            for (final d in choices) ChoiceChip(label: Text(trf('{0} days', ['$d'])), selected: _days == d, onSelected: (_) => setState(() => _days = d)),
          ],
        ),
      ],
    );
  }
}

