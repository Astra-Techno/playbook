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

  @override
  Widget build(BuildContext context) {
    final place = _place;
    final details = detailLines((data['profile'] as Map?)?['details'], fields);
    final batches = openBatches(data);
    final accepting = place['accepting_bookings'] != false;
    final summary = data['summary'] as Map?;
    final fees = batches.map((b) => num.tryParse('${b['fee']}') ?? 0).where((f) => f > 0).toList()..sort();
    void share() => sharePlace('${place['name']}', '/places/$placeId');
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: CustomScrollView(
        slivers: [
          PlaceHeroBar(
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
                const SizedBox(height: 16),
                PlaceActions(place: place, onShare: share),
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
                        for (final b in batches) _BatchCard(batch: b, onJoin: () => _join(context, b)),
                      const SizedBox(height: 24),
                      PlaceAbout(text: '${place['description'] ?? ''}'),
                      if (summaryRating(summary) != null) ...[const SizedBox(height: 20), PlaceReviews(summary: summary)],
                      const SizedBox(height: 20),
                      PlaceThingsToKnow(rows: [
                        (Icons.payments_outlined, tr('Pay the fee at the class'), tr('Each month, to the teacher')),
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
                unit: tr('a month'),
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
  const _BatchCard({required this.batch, required this.onJoin});
  final Map<String, dynamic> batch;
  final VoidCallback onJoin;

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
                  monthlyFee(b['fee']),
                  style: TextStyle(fontWeight: FontWeight.w800, color: brand.primary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: full ? null : onJoin, child: Text(full ? tr('Full') : tr('Join'))),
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

  @override
  void dispose() {
    _student.dispose();
    _age.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final r = joinBody(student: _student.text, age: _age.text);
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
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.playerSurface, borderRadius: BorderRadius.circular(12)),
          child: Text(joinFeeLine(b), style: const TextStyle(fontWeight: FontWeight.w600)),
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
      badge: active ? ticketBadge('confirmed', start, end, DateTime.now()) : tr('Left the batch'),
      dimmed: !active,
      facts: [
        if (start != null) TicketFact(trf('Next · {0}', [ticketWeekday(start)]), ticketDate(start)),
        if (start != null) TicketFact(tr('Time'), ticketTimeRange(start, end)),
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
                              Text(monthlyFee(s['fee']), style: const TextStyle(fontWeight: FontWeight.w800)),
                            ],
                          ),
                        if (s['state'] == 'active')
                          Text(tr('Pay at the class. They mark it paid.'), style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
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
  const ClassCard({super.key, required this.student});
  final Map<String, dynamic> student;

  @override
  Widget build(BuildContext context) {
    final s = student;
    final next = nextClassLine(s);
    final fee = feeLine(s);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => context.push('/classes/${s['id']}'),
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
                      if (next.isNotEmpty) Text(trf('Next class {0}', [next]), style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                      if (fee.isNotEmpty && s['state'] == 'active') Text(fee, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ClassStateBadge(state: classState(s)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
