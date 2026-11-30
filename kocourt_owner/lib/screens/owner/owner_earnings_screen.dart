import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:intl/intl.dart';
import '../../widgets/tab_phase.dart';
import '../../widgets/tab_status.dart';
import 'earnings_figures.dart';
import 'payout_request_fields.dart';

class OwnerEarningsScreen extends StatefulWidget {
  final bool active;
  const OwnerEarningsScreen({super.key, this.active = true});

  @override
  State<OwnerEarningsScreen> createState() => _OwnerEarningsScreenState();
}

class _OwnerEarningsScreenState extends State<OwnerEarningsScreen> {
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _transactions = [];
  List<Map<String, dynamic>> _payouts = [];
  List<Map<String, dynamic>> _requests = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(OwnerEarningsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final ownerId = auth.userId;
    if (ownerId == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Please sign in again.';
        });
      }
      return;
    }
    if (_summary == null && mounted) {
      setState(() => _loading = true);
    }
    String? error;
    Map<String, dynamic>? summary;
    List<Map<String, dynamic>>? transactions;
    List<Map<String, dynamic>>? payouts;
    List<Map<String, dynamic>>? requests;
    try {
      final res = await Api().get('/earnings', params: {'owner_id': ownerId});
      final data = Map<String, dynamic>.from(res.data as Map);
      final rawSummary = data['summary'];
      if (rawSummary is! Map) {
        throw const FormatException('Earnings response was incomplete.');
      }
      summary = Map<String, dynamic>.from(rawSummary);
      transactions = List<Map<String, dynamic>>.from(
        (data['transactions'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      payouts = payoutRows(data['payouts']);
      requests = payoutRows(data['payout_requests']);
    } catch (caught) {
      error = caught is FormatException
          ? caught.message
          : Api.failureMessage(caught, fallback: 'Could not load earnings.');
    }
    if (!mounted) return;
    setState(() {
      if (summary != null) {
        _summary = summary;
        _transactions = transactions ?? [];
        _payouts = payouts ?? [];
        _requests = requests ?? [];
      }
      _error = error;
      _loading = false;
    });
  }

  String _formatCurrency(dynamic val) {
    final num = double.tryParse('${val ?? 0}') ?? 0;
    return NumberFormat.currency(locale: 'en_IN', symbol: '\u20B9', decimalDigits: 0).format(num);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('Earnings')),
      body: _earningsBody(),
    );
  }

  Widget _earningsBody() {
    final summary = _summary;
    final phase = tabPhase(
      loading: _loading,
      failed: _error != null,
      hasData: summary != null,
    );
    if (phase == TabPhase.loading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }

    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.primary,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_error != null) ...[
              TabErrorBanner(message: _error!, onRetry: _load),
              const SizedBox(height: 16),
            ],
            if (summary == null && _error == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: TabEmptyMessage(
                  icon: AppIcons.wallet,
                  title: 'No earnings data yet',
                  subtitle: 'Collected payments will show up here',
                ),
              )
            else if (summary != null) ...[
              const Text(
                'Collected is online payments for venues you own, after refunds; payouts come from this. Cash and UPI taken at the desk are shown separately below and are not part of payouts.',
                style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),
              _headline(summary),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _statCard('Today', _formatCurrency(summary['today']), AppColors.secondary, Icons.calendar_today_outlined)),
                  const SizedBox(width: 12),
                  Expanded(child: _statCard('This week', _formatCurrency(summary['this_week']), context.brand.primary, Icons.trending_up)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _statCard('This month', _formatCurrency(summary['this_month']), context.brand.primary, Icons.calendar_month_outlined)),
                  const SizedBox(width: 12),
                  Expanded(child: _statCard('Paid out', _formatCurrency(moneySplit(summary)?.paidOut), const Color(0xFFB45309), Icons.payments_outlined)),
                ],
              ),
              const SizedBox(height: 12),
              Builder(builder: (context) {
                final desk = deskCollected(summary);
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFFE7F8F0), borderRadius: BorderRadius.circular(16)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('At the desk (cash and UPI)', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF04603F))),
                    const SizedBox(height: 8),
                    Row(children: [
                      for (final (label, value) in [('Today', desk.today), ('This week', desk.week), ('This month', desk.month)])
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(rupees(value), style: AppFonts.score(fontSize: 20, color: const Color(0xFF04603F))),
                            Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF2F5D4C))),
                          ]),
                        ),
                    ]),
                  ]),
                );
              }),
              const SizedBox(height: 16),
              _requestPayout(summary),
              const SizedBox(height: 24),
              Text('Payouts', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 18)),
              const SizedBox(height: 12),
              if (_payouts.isEmpty)
                Text('No payout has been recorded.', style: TextStyle(color: AppColors.textMuted))
              else
                ..._payouts.map(_payoutTile),
              const SizedBox(height: 24),
              Text('Payments', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 18)),
              const SizedBox(height: 12),
              if (_transactions.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.receipt_long, size: 40, color: AppColors.textDisabled),
                      const SizedBox(height: 8),
                      Text('No transactions yet', style: TextStyle(color: AppColors.textMuted)),
                    ],
                  ),
                )
              else
                ..._transactions.map((t) => _transactionTile(t)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28, height: 28,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(height: 12),
          Text(value, style: AppFonts.score(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textMuted)),
        ],
      ),
    );
  }

  /// v4 headline: total collected and what is still to be paid out.
  Widget _headline(Map<String, dynamic> summary) {
    final split = moneySplit(summary);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: context.brand.primary, borderRadius: BorderRadius.circular(22)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Collected', style: TextStyle(color: Color(0xFFE5DAFF), fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(_formatCurrency(split?.collected),
                      style: AppFonts.score(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, height: 1)),
                ),
              ],
            ),
          ),
          Slanted(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Not yet paid out', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: context.brand.primaryDark)),
                  Text(_formatCurrency(split?.notYetPaidOut),
                      style: AppFonts.display(fontSize: 16, fontWeight: FontWeight.w900, color: context.brand.primaryDark)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _requestPayout(Map<String, dynamic> summary) {
    final open = openPayoutRequest(_requests);
    final waiting = moneySplit(summary)?.notYetPaidOut ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'A request asks for a manual transfer. It does not mark the money as paid out.',
          style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textMuted),
        ),
        const SizedBox(height: 8),
        if (open != null)
          Text(
            'Payout requested: ${_formatCurrency(open['amount'])}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          )
        else
          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: waiting > 0 ? () => _askPayout(waiting) : null,
              child: const Text('Request payout', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
      ],
    );
  }

  Future<void> _askPayout(double waiting) async {
    final amount = TextEditingController(text: waiting.toStringAsFixed(2));
    final note = TextEditingController();
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        var sending = false;
        String? error;
        return StatefulBuilder(
          builder: (sheetContext, setSheet) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Request payout', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Amount'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: note,
                    decoration: const InputDecoration(labelText: 'Note, optional'),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: const TextStyle(color: AppColors.error)),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      onPressed: sending
                          ? null
                          : () async {
                              setSheet(() {
                                sending = true;
                                error = null;
                              });
                              try {
                                final body = payoutRequestBody(amountText: amount.text, note: note.text);
                                await Api().post('/payout-requests', data: body);
                                if (sheetContext.mounted) Navigator.pop(sheetContext, true);
                              } catch (caught) {
                                setSheet(() {
                                  sending = false;
                                  error = caught is PayoutRequestError
                                      ? caught.message
                                      : Api.failureMessage(caught, fallback: 'Could not send this request.');
                                });
                              }
                            },
                      child: const Text('Send request', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    amount.dispose();
    note.dispose();
    if (sent == true) _load();
  }

  Widget _payoutTile(Map<String, dynamic> payout) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
      child: Row(
        children: [
          const Icon(Icons.payments_outlined, size: 18, color: AppColors.warningDark),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${payout['note'] ?? 'Payout'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${payout['paid_at'] ?? ''}', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              ],
            ),
          ),
          Text(_formatCurrency(payout['amount']), style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _transactionTile(Map<String, dynamic> t) {
    final type = t['type']?.toString() ?? 'booking';
    final isSubscription = type == 'subscription';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: (isSubscription ? context.brand.primary : AppColors.secondary).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isSubscription ? AppIcons.award : Icons.receipt_long,
              size: 18,
              color: isSubscription ? context.brand.primary : AppColors.secondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t['customer_name'] ?? t['user_name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  '${t['court_name'] ?? ''} ${t['slot_time'] != null ? '\u2022 ${t['slot_time']}' : ''}',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _formatCurrency(t['amount']),
                style: AppFonts.score(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.secondary),
              ),
              const SizedBox(height: 4),
              StatusTag(isSubscription ? 'Membership' : 'Booking', tone: isSubscription ? TagTone.brand : TagTone.free),
            ],
          ),
        ],
      ),
    );
  }
}
