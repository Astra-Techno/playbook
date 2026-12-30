import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'places_logic.dart';
import '../bookings/ko_ticket.dart';
import '../../core/lang.dart';

/// The ticket for a hall, farm house or studio booking: the sessions, what was paid,
/// the balance and when it is due (paid here when the place allows it), the cancellation
/// terms as dates, and cancelling.
class HallBookingScreen extends StatefulWidget {
  final int paymentId;
  const HallBookingScreen({super.key, required this.paymentId});

  @override
  State<HallBookingScreen> createState() => _HallBookingScreenState();
}

class _HallBookingScreenState extends State<HallBookingScreen> {
  Map<String, dynamic>? _order;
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
      final res = await Api().get('/places/orders/${widget.paymentId}');
      if (!mounted) return;
      setState(() {
        _order = Map<String, dynamic>.from(res.data as Map);
        _error = null;
      });
      // The desk scans the next session's booking; a service comes to the family, so has none.
      final next = _nextSession(_order!);
      if (next != null && _order!['event_venue'] == null) {
        final pass = await loadPass(int.tryParse('${next['booking_id']}') ?? 0);
        if (mounted) setState(() => _pass = pass);
      }
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: tr('This booking could not be loaded.')));
    }
  }

  /// The first session not yet over and not cancelled, else the first one.
  static Map? _nextSession(Map<String, dynamic> o, {bool any = false}) {
    final sessions = (o['sessions'] as List? ?? const []).whereType<Map>().toList();
    final now = DateTime.now();
    for (final x in sessions) {
      final end = ticketTime(x['end']);
      if (x['status'] == 'confirmed' && (end == null || end.isAfter(now))) return x;
    }
    return any && sessions.isNotEmpty ? sessions.first : null;
  }

  Widget _ticket(Map<String, dynamic> o) {
    final x = _nextSession(o, any: true);
    final start = ticketTime(x?['start']);
    final end = ticketTime(x?['end']);
    final now = DateTime.now();
    final live = o['status'] == 'confirmed' && _nextSession(o) != null;
    final count = (o['sessions'] as List? ?? const []).length;
    final service = '${o['event_venue'] ?? ''}'.isNotEmpty;
    return KoTicket(
      name: '${o['venue'] ?? ''}',
      photo: '${o['photo'] ?? ''}',
      kind: '${o['kind'] ?? ''}',
      area: '${o['location'] ?? ''}',
      badge: live ? ticketBadge('confirmed', start, end, now) : (o['status'] == 'confirmed' ? null : tr('Cancelled')),
      dimmed: !live,
      facts: [
        // A booking over two days (a wedding package, an overnight session) says when it starts and ends.
        if (start != null && end != null && !sameDay(start, end)) ...[
          TicketFact(tr('Check-in'), '${ticketWeekday(start)} ${ticketDate(start)}, ${clock(start)}'),
          TicketFact(tr('Check-out'), '${ticketWeekday(end)} ${ticketDate(end)}, ${clock(end)}'),
        ] else ...[
          if (start != null) TicketFact(ticketWeekday(start), ticketDate(start)),
          if (start != null) TicketFact(tr('Time'), ticketTimeRange(start, end)),
        ],
        if (o['guests'] != null) TicketFact(tr('Guests'), '${o['guests']}') else if (count > 1) TicketFact(tr('Sessions'), '$count'),
      ],
      qrPayload: live && !service ? _pass.$1 : null,
      code: live && !service ? _pass.$2 : null,
      noQr: !live ? null : (service ? trf('They come to {0}', [o['event_venue']]) : trf('Show booking #{0} at the desk', [x?['booking_id'] ?? ''])),
      footer: [
        if ('${o['event_type'] ?? ''}'.isNotEmpty) '${o['event_type']}',
        if (count > 1) trf('{0} sessions', [count]),
        if (live && !service && _pass.$1 != null) tr('show this at the desk'),
      ].join(' · '),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(),
        body: LoadError(message: _error!, onRetry: _load),
      );
    }
    final o = _order;
    if (o == null) return const Scaffold(body: AppLoader.page());
    final brand = context.brand;
    final now = DateTime.now();
    final cancelled = o['status'] != 'confirmed';
    final first = orderFirstStart(o);
    final advance = installment(o, 'advance');
    final balance = installment(o, 'balance');
    final due = balanceLine(o, now);
    final terms = o['cancellation'] is Map ? o['cancellation'] as Map : null;
    final past = first != null && first.isBefore(now);
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(title: Text(tr('Your ticket'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            _ticket(o),
            const SizedBox(height: 16),
            TicketActions(actions: [
              if (!cancelled && first != null && !past)
                (Icons.event_available_rounded, tr('Calendar'),
                    () => openCalendar(context, calendarLink(title: [o['event_type'], o['venue']].where((v) => '${v ?? ''}'.isNotEmpty).join(' · '), start: first, end: ticketTime(_nextSession(o, any: true)?['end']), where: '${o['location'] ?? ''}'))),
              if ('${o['contact_phone'] ?? ''}'.trim().isNotEmpty) (Icons.call_rounded, tr('Call'), () => callPlace(context, '${o['contact_phone']}')),
              (Icons.near_me_rounded, tr('Directions'), () => openDirections(context, query: '${o['venue'] ?? ''} ${o['location'] ?? ''}')),
              (Icons.storefront_rounded, tr('Their page'), () => context.push('/places/${o['court_id']}')),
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          cancelled ? 'CANCELLED' : (past ? 'DONE' : 'BOOKED'),
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: 0.6,
                            fontWeight: FontWeight.w800,
                            color: cancelled ? AppColors.error : AppColors.secondary,
                          ),
                        ),
                      ),
                      if (o['event_type'] != null)
                        Text(
                          [o['event_type'], if (o['guests'] != null) '${o['guests']} guests'].join(' · '),
                          style: const TextStyle(color: AppColors.textSecondary),
                        ),
                    ],
                  ),
                  if ('${o['event_venue'] ?? ''}'.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.place_outlined, size: 18, color: brand.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(trf('They come to {0}', [o['event_venue']]), style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),
                  for (final line in orderSessionLines(o))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          Icon(Icons.event_rounded, size: 18, color: brand.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(line, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (due != null && !cancelled) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: (due.$2 ? AppColors.error : AppColors.accentDark).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      due.$1,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: due.$2 ? AppColors.error : AppColors.playerInk),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      canPayBalance(o) ? tr('Pay it here, or at the place.') : tr('Pay it at the place. They mark it paid here.'),
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    if (canPayBalance(o)) ...[
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _busy ? null : () => _payBalance(balance!),
                        child: Text(_busy ? tr('Please wait…') : trf('Pay balance {0}', [rupees(balance!['amount'])])),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(tr('Payments'), style: AppFonts.display(fontSize: 18, color: brand.ink)),
            const SizedBox(height: 8),
            _money(tr('Booking price'), o['total']),
            if (advance != null)
              _money(advance['status'] == 'paid' ? tr('Advance paid') : tr('Advance'), advance['amount'], note: advance['paid_online'] == true ? tr('in the app') : null),
            if (balance != null)
              _money(
                balance['status'] == 'paid' ? tr('Balance paid') : (balance['status'] == 'cancelled' ? tr('Balance (not due)') : tr('Balance due')),
                balance['amount'],
                note: balance['status'] == 'paid' ? (balance['paid_online'] == true ? tr('in the app') : tr('at the place')) : null,
              ),
            const Divider(height: 24),
            _money(tr('Paid so far'), paidSoFar(o), bold: true),
            if (terms != null && first != null && !cancelled && !past) ...[
              const SizedBox(height: 20),
              Text(tr('If plans change'), style: AppFonts.display(fontSize: 18, color: brand.ink)),
              const SizedBox(height: 8),
              for (final line in PaymentService.dayTermLines(terms, first, now: now))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check_circle_outline_rounded, size: 16, color: brand.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(line, style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary)),
                      ),
                    ],
                  ),
                ),
              if (refundPercentNow(terms, first, now) != null) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _busy ? null : () => _cancel(o, terms, first),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: BorderSide(color: AppColors.error.withValues(alpha: 0.4)),
                  ),
                  child: Text(tr('Cancel booking')),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _money(String label, Object? amount, {String? note, bool bold = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              text: label,
              children: [
                if (note != null)
                  TextSpan(
                    text: '  $note',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
              ],
            ),
            style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: bold ? AppColors.playerInk : AppColors.textSecondary),
          ),
        ),
        Text(
          rupees(amount),
          style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w700, fontSize: bold ? 17 : 15),
        ),
      ],
    ),
  );

  Future<void> _payBalance(Map balance) async {
    setState(() => _busy = true);
    final o = _order!;
    final result = await PaymentService.processPayment(
      context: context,
      amount: 0,
      type: 'balance',
      payload: {'installment_id': balance['id']},
      summary: ['${o['venue']}', ...orderSessionLines(o)],
      eventStart: orderFirstStart(o),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.success) {
      HapticFeedback.heavyImpact();
      context.toastSuccess(tr('Balance paid. You are all set.'));
      _load();
    } else if (result.error != 'Payment cancelled') {
      context.toastError(result.error ?? tr('Payment did not go through. Your balance is still due.'));
    }
  }

  Future<void> _cancel(Map o, Map terms, DateTime first) async {
    final pct = refundPercentNow(terms, first, DateTime.now()) ?? 0;
    final advance = num.tryParse('${installment(o, 'advance')?['amount'] ?? ''}') ?? 0;
    final back = (advance * pct / 100).round();
    final ok = await AppConfirmDialog.show(
      context,
      title: tr('Cancel this booking?'),
      body: [
        tr('Every session of it is cancelled and the dates go back on sale.'),
        pct > 0 ? trf('By the terms, you get back {0}% of the advance: about {1}.', [pct, rupees(back)]) : tr('By the terms, the advance is not refunded now.'),
        if (installment(o, 'balance')?['status'] == 'paid' && installment(o, 'balance')?['paid_online'] != true)
          tr('A balance paid at the place is returned by the place.'),
      ].join('\n\n'),
      cancelLabel: tr('Keep'),
      confirmLabel: tr('Cancel it'),
      destructive: true,
      icon: Icons.event_busy_rounded,
    );
    if (ok != true || !mounted) return;
    final firstId = (o['sessions'] as List).whereType<Map>().firstWhere((s) => s['status'] == 'confirmed')['booking_id'];
    setState(() => _busy = true);
    try {
      final res = await Api().delete('/bookings/$firstId');
      if (!mounted) return;
      context.toastSuccess('${res.data['message'] ?? 'Booking cancelled'}');
      _load();
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: tr('The booking could not be cancelled.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// A hall booking in the player's bookings list: one card for all its sessions.
class HallBookingCard extends StatelessWidget {
  const HallBookingCard({super.key, required this.booking});
  final Map<String, dynamic> booking;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    final start = DateTime.tryParse('${booking['start_time']}'.replaceFirst(' ', 'T'));
    final n = booking['hall_sessions'] as int? ?? 1;
    final cancelled = booking['status'] != 'confirmed';
    final paymentId = booking['payment_id'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: paymentId == null ? null : () => context.push('/hall-booking/$paymentId'),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.playerBorder),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
                  child: Icon(Icons.celebration_outlined, color: brand.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${booking['court_name'] ?? 'Your booking'}', style: AppFonts.display(fontSize: 17, color: brand.ink)),
                      Text(
                        [
                          if ('${booking['event_type'] ?? ''}'.isNotEmpty) '${booking['event_type']}',
                          if (start != null) trDay(start),
                          n == 1 ? '1 session' : '$n sessions',
                        ].join(' · '),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                if (cancelled)
                  Text(
                    tr('Cancelled'),
                    style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700),
                  )
                else if (paymentId != null)
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether two times fall on the same calendar day.
bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
