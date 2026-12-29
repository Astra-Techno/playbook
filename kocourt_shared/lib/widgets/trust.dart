import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/fonts.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../services/payment_service.dart';

/// Step 6, trust (docs/trust/TRUST.md): what comes back if a booking is cancelled, before paying
/// and on the ticket, and why a customer can trust a place.

String _t(String english, [List<Object?> values = const []]) => PaymentService.t(english, values);

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Today 6 PM", "Tomorrow 7 AM", "Sat 9 Jan 6 PM", from the server's "2027-01-09 18:00".
String cancelWhen(String? at, {DateTime? now}) {
  final d = DateTime.tryParse('${at ?? ''}'.replaceFirst(' ', 'T'));
  if (d == null) return '';
  final n = now ?? DateTime.now();
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  final day = diff == 0
      ? _t('Today')
      : diff == 1
          ? _t('Tomorrow')
          : '${_t(_dayNames[d.weekday - 1])} ${d.day} ${_t(_monthNames[d.month - 1])}';
  return '$day ${clock(d)}';
}

/// "Today", "Tomorrow", "Sat 9 Jan": the day of a server time, without the time.
String cancelDay(String? at, {DateTime? now}) {
  final d = DateTime.tryParse('${at ?? ''}'.replaceFirst(' ', 'T'));
  if (d == null) return '';
  final n = now ?? DateTime.now();
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (diff == 0) return _t('Today');
  if (diff == 1) return _t('Tomorrow');
  if (diff == -1) return _t('Yesterday');
  final base = '${_t(_dayNames[d.weekday - 1])} ${d.day} ${_t(_monthNames[d.month - 1])}';
  return d.year == n.year ? base : '$base ${d.year}';
}

String _rupees(Object? paise) => rupees((paise is num ? paise : num.tryParse('$paise') ?? 0) / 100);

List<Map> _steps(Map? cancel) => cancel == null || cancel['steps'] is! List ? const [] : [for (final s in cancel['steps'] as List) if (s is Map) s];

/// "Free till Tue 6 PM", or null when nothing comes back in full any more.
String? freeTill(Map? cancel, {DateTime? now}) {
  final steps = _steps(cancel);
  if (steps.isEmpty || steps.first['percent'] != 100 || steps.first['until'] == null) return null;
  return _t('Free till {0}', [cancelWhen('${steps.first['until']}', now: now)]);
}

/// "If your plans change": a bar of steps, all back, half back, nothing back, with when each ends.
class CancelSteps extends StatelessWidget {
  const CancelSteps({super.key, required this.cancel, this.now});

  final Map cancel;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final steps = _steps(cancel);
    final enabled = cancel['enabled'] != false;
    final free = freeTill(cancel, now: now);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(_t('If your plans change'), style: AppFonts.display(fontSize: 16, color: AppColors.primary))),
              if (free != null)
                Flexible(
                  child: Text(free, textAlign: TextAlign.end, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.secondary)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!enabled || steps.isEmpty)
            Text(_t('This place does not take cancellations in the app.'), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, s) in steps.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(flex: s['until'] == null ? 2 : 3, child: _Step(step: s, now: now)),
                ],
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(
            _t('Refunds go back to how you paid, in 5–7 days. The KoCourt fee comes back only on a full refund. If the place cancels, everything comes back.'),
            style: const TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.step, this.now});

  final Map step;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final percent = step['percent'] is num ? (step['percent'] as num).toInt() : 0;
    final (label, bar, ink) = percent >= 100
        ? (_t('All back'), AppColors.secondary, AppColors.secondary)
        : percent > 0
            ? (percent == 50 ? _t('Half back') : _t('{0}% back', [percent]), AppColors.amber, AppColors.warningDark)
            : (_t('Nothing back'), const Color(0xFFD9D3C5), AppColors.primary);
    final until = step['until'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(height: 8, decoration: BoxDecoration(color: bar, borderRadius: BorderRadius.circular(99))),
        const SizedBox(height: 8),
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: ink)),
        Text(until == null ? _t('After that') : _t('Till {0}', [cancelWhen('$until', now: now)]),
            style: const TextStyle(fontSize: 11.5, height: 1.3, color: AppColors.textSecondary)),
      ],
    );
  }
}

/// On the ticket: "Cancel now and ₹414 comes back", and when free cancelling ends.
class CancelNowLine extends StatelessWidget {
  const CancelNowLine({super.key, required this.cancel, this.now});

  final Map cancel;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    if (cancel['enabled'] == false) return const SizedBox.shrink();
    final back = cancel['now'] is Map ? (cancel['now'] as Map)['paise'] : 0;
    final paise = back is num ? back : 0;
    final steps = _steps(cancel);
    final n = now ?? DateTime.now();
    String? ends;
    if (steps.isNotEmpty && steps.first['until'] != null) {
      final until = DateTime.tryParse('${steps.first['until']}'.replaceFirst(' ', 'T'));
      final first = steps.first['percent'] == 100;
      if (until != null && until.isAfter(n)) {
        final hours = until.difference(n).inHours;
        final when = cancelWhen('${steps.first['until']}', now: now);
        final days = until.difference(n).inDays;
        final left = hours < 1
            ? _t('less than an hour')
            : hours == 1
                ? _t('1 hour')
                : hours < 48
                    ? _t('{0} hours', [hours])
                    : _t('{0} days', [days]);
        ends = first ? _t('Free cancellation ends in {0} ({1}).', [left, when]) : _t('This amount drops in {0} ({1}).', [left, when]);
      }
    }
    final good = paise > 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: good ? const Color(0xFFE6F4EE) : AppColors.creamDeep,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: good ? AppColors.secondary : AppColors.playerBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(good ? _t('Cancel now and {0} comes back', [_rupees(paise)]) : _t('Cancelling now gives nothing back'),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: good ? AppColors.secondary : AppColors.primary)),
          if (ends != null) ...[
            const SizedBox(height: 2),
            Text(ends, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}

/// "Why you can trust this place", from GET /places/{id}/trust. [onHelp] opens Help.
Future<void> showTrustSheet(BuildContext context, int placeId, {VoidCallback? onHelp}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => _TrustSheet(placeId: placeId, onHelp: onHelp),
  );
}

class _TrustSheet extends StatefulWidget {
  const _TrustSheet({required this.placeId, this.onHelp});

  final int placeId;
  final VoidCallback? onHelp;

  @override
  State<_TrustSheet> createState() => _TrustSheetState();
}

class _TrustSheetState extends State<_TrustSheet> {
  Map? _trust;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.placeId}/trust');
      if (!mounted) return;
      setState(() => _trust = res.data is Map ? (res.data as Map)['trust'] as Map? : null);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _trust;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(_t('Why you can trust this place'), style: AppFonts.display(fontSize: 19, color: AppColors.primary))),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded), tooltip: _t('Close')),
              ],
            ),
            const SizedBox(height: 4),
            if (t == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: _failed
                      ? Text(_t('Could not load this. Try again later.'), style: const TextStyle(color: AppColors.textSecondary))
                      : const CircularProgressIndicator(),
                ),
              )
            else
              ..._rows(t),
          ],
        ),
      ),
    );
  }

  List<Widget> _rows(Map t) {
    final verified = t['verified'] == true;
    final on = '${t['verified_on'] ?? ''}';
    final d = DateTime.tryParse(on);
    final rating = t['rating'];
    final reviews = t['reviews'] is num ? (t['reviews'] as num).toInt() : 0;
    final booked = t['booked_month'] is num ? (t['booked_month'] as num).toInt() : 0;
    final rows = <(IconData, Color, Color, String, String)>[
      if (verified)
        (Icons.verified_rounded, AppColors.amber, const Color(0xFFFFF4DF), _t('Verified by KoCourt'),
            d == null ? _t('KoCourt checked this place.') : _t('KoCourt checked this place on {0}.', ['${d.day} ${_t(_monthNames[d.month - 1])} ${d.year}'])),
      if (rating != null && reviews > 0)
        (Icons.star_outline_rounded, AppColors.warningDark, const Color(0xFFFFF4DF), _t('{0} from {1} people who came here', [rating, reviews]),
            _t('Only people who booked through KoCourt can rate.'))
      else
        (Icons.star_outline_rounded, AppColors.warningDark, const Color(0xFFFFF4DF), _t('No ratings yet'), _t('Only people who booked through KoCourt can rate.')),
      if (booked > 0)
        (Icons.calendar_today_rounded, AppColors.primary, AppColors.creamDeep, booked == 1 ? _t('Booked once this month') : _t('Booked {0} times this month', [booked]),
            _t('On KoCourt, by people near you.')),
      (Icons.lock_outline_rounded, AppColors.secondary, const Color(0xFFE6F4EE), _t('Your money is safe'),
          _t('You pay through KoCourt. If the place cancels, all of it comes back.')),
      (Icons.chat_bubble_outline_rounded, AppColors.primary, AppColors.creamDeep, _t('Help when you need it'), _t('Chat with KoCourt about any booking.')),
    ];
    return [
      for (final (i, r) in rows.indexed) ...[
        if (i > 0) const Divider(height: 1, color: AppColors.playerBorder),
        InkWell(
          onTap: i == rows.length - 1 && widget.onHelp != null
              ? () {
                  Navigator.pop(context);
                  widget.onHelp!();
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: r.$3, borderRadius: BorderRadius.circular(10)),
                  child: Icon(r.$1, size: 20, color: r.$2),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.$4,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: r.$1 == Icons.lock_outline_rounded ? AppColors.secondary : AppColors.primary)),
                      const SizedBox(height: 2),
                      Text(r.$5, style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                if (i == rows.length - 1 && widget.onHelp != null) const Icon(Icons.chevron_right_rounded, color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ],
    ];
  }
}
