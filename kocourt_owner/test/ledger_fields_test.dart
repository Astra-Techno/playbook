import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/admin/ledger_fields.dart';

void main() {
  test('ledger rows read the server keys and the direction', () {
    final data = {
      'totals': {'credits': 1200, 'debits': '450.5', 'balance': 749.5},
      'entries': [
        {'kind': 'refund', 'amount': 150, 'dated': '2026-12-18 09:30:00', 'label': 'Smash Arena', 'party': 'Customer refund', 'direction': 'debit'},
        {'kind': 'booking', 'amount': '600.00', 'dated': '2026-12-17 18:00:00', 'label': 'Smash Arena', 'party': 'Priya', 'direction': 'credit'},
        {'kind': 'payout', 'amount': 300.5, 'dated': null, 'label': 'Payout', 'party': 'Platform'},
      ],
    };
    final rows = ledgerEntries(data);
    expect(rows, hasLength(3));
    expect(rows[0].credit, isFalse, reason: 'a refund is money out');
    expect(rows[0].kindLabel, 'Refund');
    expect(rows[1].credit, isTrue);
    expect(rows[1].amount, 600);
    expect(rows[1].dated, DateTime(2026, 12, 17, 18));
    expect(rows[1].party, 'Priya');
    expect(rows[2].credit, isFalse, reason: 'no direction: a payout is money out');
    expect(rows[2].dated, isNull);
    final totals = ledgerTotals(data)!;
    expect(totals.debits, 450.5);
    expect(totals.balance, 749.5);
  });

  test('an empty or odd response gives no rows', () {
    expect(ledgerEntries({}), isEmpty);
    expect(ledgerEntries({'entries': 'x'}), isEmpty);
    expect(ledgerTotals({}), isNull);
  });
}
