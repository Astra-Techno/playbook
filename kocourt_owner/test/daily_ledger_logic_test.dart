import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/daily_ledger_logic.dart';

void main() {
  final court = {'open_time': '05:00:00', 'close_time': '22:00:00'};

  test('one row per hour from opening to closing', () {
    expect(ledgerHours(court), hasLength(17));
    expect(ledgerHours(court).first, 5);
    expect(ledgerHours({'open_time': '06:00:00', 'close_time': '00:00:00'}).last, 23);
    expect(ledgerHourLabel(5), '5 AM');
    expect(ledgerHourLabel(12), '12 PM');
    expect(ledgerStartTime(7), '07:00');
  });

  test('a one-court venue has one column; spaces get their own', () {
    expect(ledgerColumns([]).single.spaceId, isNull);
    final cols = ledgerColumns([
      {'id': 10, 'name': 'Court 1'},
      {'id': 11, 'name': 'Court 2'},
    ]);
    expect(cols.map((c) => c.label), ['Court 1', 'Court 2']);
  });

  test('bookings fill their courts, blocks close them, the rest is free to write', () {
    final cols = ledgerColumns([
      {'id': 10, 'name': 'Court 1'},
      {'id': 11, 'name': 'Court 2'},
    ]);
    final page = ledgerPage(
      date: '2027-01-04',
      court: court,
      columns: cols,
      bookings: [
        {'id': 1, 'sub_court_id': 10, 'start_time': '2027-01-04 06:00:00', 'end_time': '2027-01-04 08:00:00', 'guest_name': 'Ravi', 'total_price': 1000, 'collection_method': 'cash', 'status': 'confirmed'},
        {'id': 2, 'sub_court_id': 11, 'start_time': '2027-01-04 06:00:00', 'end_time': '2027-01-04 07:00:00', 'user_name': 'Priya', 'total_price': 500, 'collection_method': 'pay_at_venue', 'status': 'confirmed'},
        {'id': 3, 'sub_court_id': 11, 'start_time': '2027-01-04 09:00:00', 'end_time': '2027-01-04 10:00:00', 'guest_name': 'Gone', 'total_price': 500, 'status': 'cancelled'},
      ],
      blocks: [
        {'sub_court_id': null, 'start_time': '2027-01-04 12:00:00', 'end_time': '2027-01-04 13:00:00', 'reason': 'Cleaning'},
      ],
    );
    final six = page.firstWhere((r) => r.hour == 6);
    expect(six.cells[0].kind, LedgerCellKind.booked);
    expect(six.cells[0].name, 'Ravi');
    expect(six.cells[0].amount, 1000);
    expect(six.cells[1].method, 'pay_at_venue');
    final seven = page.firstWhere((r) => r.hour == 7);
    expect(seven.cells[0].kind, LedgerCellKind.continued);
    expect(seven.cells[0].amount, 0, reason: 'the amount is written once, on the first line');
    expect(seven.cells[1].kind, LedgerCellKind.free);
    expect(page.firstWhere((r) => r.hour == 9).cells[1].kind, LedgerCellKind.free, reason: 'a cancelled booking frees the line');
    final noon = page.firstWhere((r) => r.hour == 12);
    expect(noon.cells.every((c) => c.kind == LedgerCellKind.closed), isTrue, reason: 'a whole-venue block closes every court');
    expect(noon.cells.first.name, 'Cleaning');
  });
}
