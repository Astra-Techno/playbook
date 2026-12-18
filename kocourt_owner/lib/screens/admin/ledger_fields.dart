// Pure parsing for the ledger (tested in test/ledger_fields_test.dart).
// Shape of `GET /earnings/ledger`:
//   {totals: {credits, debits, balance}, entries: [{id, kind, amount, dated, label, party, direction, balance}]}

class LedgerEntry {
  final String kind; // booking | subscription | payout | refund
  final double amount;
  final DateTime? dated;
  final String label;
  final String party;
  final bool credit;

  const LedgerEntry({
    required this.kind,
    required this.amount,
    required this.dated,
    required this.label,
    required this.party,
    required this.credit,
  });

  /// English name of the kind of entry (translated by the screen).
  String get kindLabel => switch (kind) {
        'booking' => 'Booking',
        'subscription' => 'Membership',
        'payout' => 'Payout',
        'refund' => 'Refund',
        _ => 'Entry',
      };
}

class LedgerTotals {
  final double credits;
  final double debits;
  final double balance;
  const LedgerTotals(this.credits, this.debits, this.balance);
}

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

List<LedgerEntry> ledgerEntries(Map<String, dynamic> data) {
  final raw = data['entries'];
  if (raw is! List) return const [];
  return [
    for (final row in raw.whereType<Map>())
      LedgerEntry(
        kind: '${row['kind'] ?? ''}',
        amount: _num(row['amount']),
        dated: DateTime.tryParse('${row['dated'] ?? ''}'.replaceFirst(' ', 'T')),
        label: '${row['label'] ?? ''}'.trim(),
        party: '${row['party'] ?? ''}'.trim(),
        // Older servers sent no direction: payouts and refunds are money out.
        credit: row['direction'] == null ? !['payout', 'refund'].contains(row['kind']) : row['direction'] == 'credit',
      ),
  ];
}

LedgerTotals? ledgerTotals(Map<String, dynamic> data) {
  final t = data['totals'];
  if (t is! Map) return null;
  return LedgerTotals(_num(t['credits']), _num(t['debits']), _num(t['balance']));
}
