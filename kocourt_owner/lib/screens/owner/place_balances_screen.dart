import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:url_launcher/url_launcher.dart';
import 'owner_copy.dart';
import 'place_fields.dart';

/// Balances at a hall, farm house or studio: what customers still owe before their event,
/// soonest first, and what was collected. A balance paid at the venue is marked here.
class PlaceBalancesScreen extends StatefulWidget {
  final int courtId;
  final bool canCollect;
  const PlaceBalancesScreen({super.key, required this.courtId, this.canCollect = true});

  @override
  State<PlaceBalancesScreen> createState() => _PlaceBalancesScreenState();
}

class _PlaceBalancesScreenState extends State<PlaceBalancesScreen> {
  bool _due = true;
  List<Map<String, dynamic>> _rows = const [];
  Map<String, dynamic> _summary = const {};
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await Api().get('/places/${widget.courtId}/balances', params: {'status': _due ? 'due' : 'paid'});
      if (!mounted) return;
      setState(() {
        _rows = balanceRows(res.data);
        _summary = res.data is Map && res.data['summary'] is Map ? Map<String, dynamic>.from(res.data['summary']) : const {};
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = Api.failureMessage(e, fallback: ot('Could not load balances.'));
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(ot('Balances'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (v, label) in [(true, ot('To collect')), (false, ot('Collected'))])
                  ChoiceChip(
                    label: Text(label),
                    selected: _due == v,
                    onSelected: (_) {
                      setState(() => _due = v);
                      _load();
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _error != null
                ? LoadError(message: _error!, onRetry: _load)
                : _loading && _rows.isEmpty
                ? const AppLoader()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      children: [
                        if (_rows.isNotEmpty) _total(),
                        if (_rows.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              _due ? ot('No balances to collect.') : ot('No balances collected yet.'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        for (final b in _rows) _card(b),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _total() {
    final overdue = (_summary['overdue'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.ownerPrimary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_due ? ot('Still to collect') : ot('Collected'), style: const TextStyle(color: AppColors.textSecondary)),
                Text(inr(_summary['amount']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          if (_due && overdue > 0)
            Text(
              overdue == 1 ? ot('1 late') : otf('{0} late', [overdue]),
              style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700),
            ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> b) {
    final now = DateTime.now();
    final overdue = b['overdue'] == true;
    final (template, values) = dueTemplate(b['due_at']?.toString(), now);
    final phone = '${b['phone'] ?? ''}';
    final first = DateTime.tryParse('${b['first_start']}'.replaceFirst(' ', 'T'));
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    [b['customer'] ?? ot('Customer'), if ('${b['event_type'] ?? ''}'.isNotEmpty) b['event_type']].join(' · '),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
                Text(inr(b['amount']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 4),
            if (first != null)
              Text(
                [
                  otDay(first, relative: false),
                  if ((b['sessions'] as num? ?? 1) > 1) otf('{0} sessions', [b['sessions']]),
                  otf('Total {0}', [inr(b['total'])]),
                ].join(' · '),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            const SizedBox(height: 4),
            if (_due)
              Text(
                otf(template, values),
                style: TextStyle(fontWeight: FontWeight.w700, color: overdue ? AppColors.error : AppColors.textPrimary),
              )
            else
              Text(
                otf('Paid by {0}', [ot(b['method'] == 'cash' ? 'Cash' : (b['method'] == 'external_upi' ? 'UPI' : 'the app'))]),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            Text(
              b['source'] == 'diary' ? ot('From your diary') : ot('Booked in the app'),
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            Wrap(
              spacing: 4,
              children: [
                if (phone.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse('tel:$phone')),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: Text(ot('Call')),
                  ),
                if (_due && widget.canCollect)
                  TextButton.icon(onPressed: () => _collect(b), icon: const Icon(Icons.check_circle_outline, size: 18), label: Text(ot('Mark as paid'))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _collect(Map<String, dynamic> b) async {
    final method = await showAppSheet<String>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(otf('{0} received at the venue', [inr(b['amount'])]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(ot('How was it paid?'), style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, 'cash'), icon: const Icon(Icons.payments_outlined), label: Text(ot('Cash'))),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: () => Navigator.pop(ctx, 'external_upi'), icon: const Icon(Icons.qr_code_2), label: Text(ot('UPI'))),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: Text(ot('Cancel'))),
        ],
      ),
    );
    if (method == null || !mounted) return;
    try {
      await Api().post('/places/installments/${b['installment_id']}/collect', data: {'method': method});
      if (!mounted) return;
      context.toastSuccess(ot('Balance recorded as paid at the venue.'));
      _load();
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: ot('Could not record the balance.')));
    }
  }
}
