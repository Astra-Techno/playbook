import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../owner/owner_copy.dart';
import '../../widgets/tab_status.dart';
import 'ledger_fields.dart';

/// Every online payment, refund and payout for the signed-in owner, newest first.
/// Rows come from `GET /earnings/ledger` (the owner is taken from the token).
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  List<LedgerEntry> _entries = [];
  LedgerTotals? _totals;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/earnings/ledger');
      final data = Map<String, dynamic>.from(res.data as Map);
      _entries = ledgerEntries(data);
      _totals = ledgerTotals(data);
      _error = null;
    } catch (caught) {
      _error = Api.failureMessage(caught, fallback: ot('Could not load the ledger.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final totals = _totals;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(ot('All payments'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: _loading
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.primary,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_error!, style: const TextStyle(color: AppColors.error)),
                    ),
                  if (totals != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        children: [
                          Expanded(child: _total(ot('Money in'), rupees(totals.credits), AppColors.secondary)),
                          const SizedBox(width: 8),
                          Expanded(child: _total(ot('Money out'), rupees(totals.debits), AppColors.primary)),
                          const SizedBox(width: 8),
                          Expanded(child: _total(ot('Balance'), rupees(totals.balance), AppColors.textPrimary)),
                        ],
                      ),
                    ),
                  if (_entries.isEmpty && _error == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 80),
                      child: TabEmptyMessage(
                        icon: Icons.receipt_long,
                        title: ot('No entries yet'),
                        subtitle: ot('Online payments, refunds and payouts will show up here'),
                      ),
                    ),
                  for (final e in _entries) _row(e),
                ],
              ),
            ),
    );
  }

  Widget _total(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: AppFonts.score(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
        ],
      ),
    );
  }

  Widget _row(LedgerEntry e) {
    final color = e.credit ? AppColors.secondary : AppColors.primary;
    final when = e.dated;
    final sub = [
      ot(e.kindLabel),
      if (e.party.isNotEmpty) e.party,
      if (when != null) '${otDay(when)} · ${clock(when)}',
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
            child: Icon(e.credit ? Icons.arrow_downward : Icons.arrow_upward, size: 18, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.label.isEmpty ? ot(e.kindLabel) : e.label,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(sub, style: const TextStyle(fontSize: 12, color: AppColors.textMuted), maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${e.credit ? '+' : '−'}${rupees(e.amount)}',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: color),
          ),
        ],
      ),
    );
  }
}
