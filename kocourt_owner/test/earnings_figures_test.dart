import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/earnings_figures.dart';

void main() {
  test('collected and paid out stay separate', () {
    final split = moneySplit({
      'total_earned': 1000,
      'total_paid_out': 400,
      'not_yet_paid_out': 600,
    });
    expect(split, isNotNull);
    expect(split!.collected, 1000);
    expect(split.paidOut, 400);
    expect(split.notYetPaidOut, 600);
  });

  test('a payout above collected stays negative', () {
    final split = moneySplit({
      'total_earned': '100',
      'total_paid_out': '250',
      'not_yet_paid_out': -150,
    });
    expect(split!.notYetPaidOut, -150);
  });

  test('today collected requires the owner payment summary', () {
    final day = dayCollected({
      'total_earned': 1000,
      'today': 80,
      'this_week': 240,
    });
    expect(day!.today, 80);
    expect(day.thisWeek, 240);
    expect(dayCollected({'total': 500, 'today': 40, 'this_week': 80}), isNull);
  });

  test('booking prices are not a payout summary', () {
    expect(moneySplit({'total': 500, 'today': 40, 'this_week': 80}), isNull);
  });

  test('payout rows are their own list', () {
    expect(payoutRows([
      {'id': 1, 'amount': 400, 'note': 'October'},
    ]).single['amount'], 400);
    expect(payoutRows(null), isEmpty);
  });

  test('desk takings stay separate from online and are added only for the day total', () {
    final summary = {
      'total_earned': 1000, 'today': 80, 'this_week': 240,
      'desk': {'today': 600, 'this_week': 1800, 'this_month': 5400},
    };
    final desk = deskCollected(summary);
    expect([desk.today, desk.week, desk.month], [600, 1800, 5400]);
    final day = dayCollected(summary)!;
    expect(day.today, 80, reason: 'online stays online');
    expect(day.allToday, 680);
    expect(day.allWeek, 2040);
    expect(moneySplit({...summary, 'total_paid_out': 0})!.collected, 1000, reason: 'payouts ignore the desk');
  });

  test('older servers without desk figures read as zero', () {
    expect(deskCollected({'total_earned': 1}).today, 0);
    expect(dayCollected({'total_earned': 1, 'today': 5, 'this_week': 9})!.allToday, 5);
  });
}
