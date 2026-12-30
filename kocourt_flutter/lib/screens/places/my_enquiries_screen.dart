import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'places_logic.dart';
import '../../core/lang.dart';

/// The player's enquiries to halls, farm houses and studios: waiting, priced (pay the
/// advance to book), booked, or closed. A priced quote holds the dates until it runs out.
class MyEnquiriesScreen extends StatefulWidget {
  const MyEnquiriesScreen({super.key});

  @override
  State<MyEnquiriesScreen> createState() => _MyEnquiriesScreenState();
}

class _MyEnquiriesScreenState extends State<MyEnquiriesScreen> {
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = true;
  String? _error;
  int? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/enquiries/mine');
      if (!mounted) return;
      setState(() {
        _rows = myEnquiries(res.data);
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = Api.failureMessage(e, fallback: tr('Your enquiries could not be loaded.'));
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = _rows.where(enquiryOpen).toList();
    final closed = _rows.where((e) => !enquiryOpen(e)).toList();
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(title: Text(tr('My enquiries'))),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : _loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                children: [
                  if (_rows.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        tr('No enquiries yet. Find a hall, farm house or studio on Home, pick dates and send an enquiry.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  for (final g in enquiryGroups(open)) g.length == 1 ? _card(g.first) : _group(g),
                  if (closed.isNotEmpty) ...[
                    Padding(
                      padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
                      child: Text(
                        tr('Earlier'),
                        style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.textSecondary),
                      ),
                    ),
                    for (final e in closed) _card(e),
                  ],
                ],
              ),
            ),
    );
  }

  /// Enquiries sent together: one heading, then each business, priced ones first, cheapest first.
  Widget _group(List<Map<String, dynamic>> g) {
    final quoted = g.where((e) => e['status'] == 'quoted').length;
    final cheapest = cheapestQuote(g);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 2),
      decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trf('Compare {0} prices', [g.length]), style: AppFonts.display(fontSize: 17, color: context.brand.ink)),
                Text(
                  [
                    quoted == 0 ? tr('Waiting for prices') : trf('{0} of {1} have replied', [quoted, g.length]),
                    tr('Paying one withdraws the others'),
                  ].join(' · '),
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          for (final e in g) _card(e, cheapest: e['id'] == cheapest),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> e, {bool cheapest = false}) {
    final brand = context.brand;
    final status = '${e['status']}';
    final quote = e['quote'] is Map ? e['quote'] as Map : null;
    final now = DateTime.now();
    final payable = canPayQuote(e, now);
    final expires = DateTime.tryParse('${quote?['expires_at'] ?? ''}'.replaceFirst(' ', 'T'));
    final color = switch (status) {
      'quoted' => brand.primary,
      'booked' => AppColors.secondary,
      'new' => AppColors.accentDark,
      _ => AppColors.textMuted,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: payable ? brand.primary.withValues(alpha: 0.5) : AppColors.playerBorder, width: payable ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => context.push('/places/${e['place_id']}'),
                  child: Text('${e['place']}', style: AppFonts.display(fontSize: 17, color: brand.ink)),
                ),
              ),
              const SizedBox(width: 8),
              // Flexible: a long state (in Tamil) wraps instead of squeezing the name.
              Flexible(
                child: Text(
                  enquiryWordAmong(e, _rows),
                  textAlign: TextAlign.end,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text([e['event_type'], if (e['guests'] != null) trf('{0} guests', [e['guests']])].join(' · '), style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          for (final line in enquiryLines(e)) Text(line, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (siteVisitLine(e) case final visit?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(visit, style: TextStyle(fontWeight: FontWeight.w700, color: context.brand.primary)),
            ),
          // A service comes to the family's event: where.
          if ('${e['venue'] ?? ''}'.trim().isNotEmpty) Text(trf('At {0}', [e['venue']]), style: const TextStyle(color: AppColors.textSecondary)),
          if (quote != null && status != 'withdrawn' && status != 'declined') ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Flexible(
                  child: Text(trf('Price for everything: {0}', [rupees(quote['price'])]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                if (cheapest) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.secondary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
                    child: Text(
                      tr('Lowest'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.secondary),
                    ),
                  ),
                ],
              ],
            ),
            if ('${quote['note'] ?? ''}'.trim().isNotEmpty)
              Text(
                '“${quote['note']}”',
                style: const TextStyle(fontStyle: FontStyle.italic, color: AppColors.textSecondary),
              ),
            if (payable && quote['token'] is num)
              Text(
                trf('Pay a token of {0} now to book the date. The rest is due later.', [rupees(quote['token'])]),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            if (payable && expires != null)
              Text(
                trf('Your dates are held until {0}, {1}', [trDay(expires), clock(expires)]),
                style: TextStyle(fontSize: 13, color: brand.primary, fontWeight: FontWeight.w600),
              ),
          ],
          if (status == 'booked' && bookedPaymentId(e) != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.push('/hall-booking/${bookedPaymentId(e)}'),
                icon: const Icon(Icons.confirmation_number_outlined, size: 18),
                label: Text(tr('View booking')),
              ),
            ),
          if (status == 'new')
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                tr('The place will reply with a price. Your dates are not held until then.'),
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
          if (enquiryOpen(e)) ...[
            const SizedBox(height: 12),
            // Wrap: in Tamil the two buttons may not fit side by side.
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (payable)
                  FilledButton(
                    onPressed: _busy == null ? () => _pay(e) : null,
                    child: Text(_busy == e['id'] ? tr('Please wait…') : quote?['token'] is num ? trf('Pay {0} token to book', [rupees(quote!['token'])]) : tr('Pay advance to book')),
                  ),
                TextButton(onPressed: _busy == null ? () => _withdraw(e) : null, child: Text(tr('Withdraw'))),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pay(Map<String, dynamic> e) async {
    setState(() => _busy = e['id'] as int?);
    final result = await PaymentService.processPayment(
      context: context,
      amount: 0,
      type: 'day',
      payload: {'court_id': e['place_id'], 'enquiry_id': e['id']},
      summary: ['${e['place']}', ...enquiryLines(e), if (_siblings(e) > 0) _siblings(e) == 1 ? tr('Your other enquiry is withdrawn when this is paid') : trf('Your {0} other enquiries are withdrawn when this is paid', [_siblings(e)])],
      eventStart: firstStart(e),
    );
    if (!mounted) return;
    setState(() => _busy = null);
    if (result.success) {
      HapticFeedback.heavyImpact();
      context.toastSuccess(tr('Booked. Your advance is paid.'));
      _load();
    } else if (result.error != 'Payment cancelled') {
      context.toastError(result.error ?? tr('Payment did not go through. Nothing was booked.'));
    }
  }

  /// Open enquiries sent together with this one.
  int _siblings(Map e) => '${e['request_key'] ?? ''}'.isEmpty
      ? 0
      : _rows.where((o) => o['id'] != e['id'] && o['request_key'] == e['request_key'] && enquiryOpen(o)).length;

  Future<void> _withdraw(Map<String, dynamic> e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Withdraw this enquiry?')),
        content: Text(
          e['status'] == 'quoted' ? tr('The place’s price is dropped and your dates are freed for others.') : tr('The place is told you no longer need it.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Keep'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('Withdraw'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = e['id'] as int?);
    try {
      await Api().post('/enquiries/${e['id']}/withdraw');
      if (!mounted) return;
      context.toastSuccess(tr('Enquiry withdrawn.'));
      _load();
    } catch (err) {
      if (mounted) context.toastError(Api.failureMessage(err, fallback: tr('The enquiry could not be withdrawn.')));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }
}
