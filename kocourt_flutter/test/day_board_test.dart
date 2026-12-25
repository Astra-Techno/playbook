import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/court_details/court_picker.dart';
import 'package:kocourt/screens/court_details/day_board.dart';
import 'package:kocourt/screens/search/court_list_params.dart';

// The same day as frontend/tests/dayBoard.test.js, so the app and the website agree.
Map<String, dynamic> slot(int hour, bool free, [num price = 500, String? members, int? left]) =>
    {'hour': hour, 'free': free, 'price': price, 'members': members, 'left': left};

final board = {
  'hours': [17, 18, 19, 20],
  'spaces': [
    {'id': 1, 'name': 'Court A', 'slots': [slot(17, true), slot(18, false), slot(19, false), slot(20, true)]},
    {'id': 2, 'name': 'Court B', 'slots': [slot(17, true, 700), slot(18, true, 700), slot(19, false, 700), slot(20, true, 700, 'evening')]},
  ],
};
const date = '2026-12-26';
final now = DateTime(2026, 12, 26, 17, 5);

void main() {
  test('each hour says how many courts are free and from what price', () {
    final rows = hourRows(board, date: date, now: DateTime(2026, 12, 26, 9));
    expect([for (final r in rows) (r.hour, r.state, r.free, r.from)], [
      (17, HourState.free, 2, 500.0),
      (18, HourState.free, 1, 700.0),
      (19, HourState.full, 0, null),
      (20, HourState.free, 1, 500.0),
    ]);
    expect(rows[2].price, 500, reason: 'a full hour still has its price for the band');
    expect(rows[0].varies, isTrue, reason: 'Court A 500, Court B 700');
  });

  test('an hour that has started is past', () {
    expect(hourRows(board, date: date, now: now).first.state, HourState.past);
  });

  test('member hours open only with the right membership', () {
    final only = {'hours': [20], 'spaces': [(board['spaces']! as List)[1]]};
    expect(hourRows(only, date: date, now: now).single.state, HourState.members);
    expect(hourRows(only, date: date, now: now, covers: (band) => band == 'evening').single.state, HourState.free);
    expect(courtsFor(only, [20]).single.locked, [20]);
  });

  test('courts for the chosen hours: the total, or what stops them', () {
    final courts = courtsFor(board, [17, 18]);
    expect((courts[0].free, courts[0].taken.join()), (false, '18'));
    expect((courts[1].free, courts[1].total), (true, 1400.0));
    expect(courtsFor(board, []), isEmpty);
    expect(courtHourPrice(board, 2, 18), 700);
  });

  test('the only free court is ticked; with several the player picks; a picked one stays', () {
    expect(courtToTick(courtsFor(board, [18]), null)?.id, 2);
    expect(courtToTick(courtsFor(board, [17]), null), isNull);
    expect(courtToTick(courtsFor(board, [17]), 1)?.id, 1);
    expect(courtToTick(courtsFor(board, [18]), 1)?.id, 2, reason: 'A went at 6 PM, B is the one left');
    expect(courtToTick(courtsFor(board, [19]), null), isNull);
  });

  test('a venue without spaces books as one court', () {
    final gym = {'hours': [18], 'spaces': [{'id': null, 'name': null, 'slots': [slot(18, true, 80, null, 4)]}]};
    expect(hourRows(gym, date: date, now: now).single.left, 4);
    final court = courtToTick(courtsFor(gym, [18]), null)!;
    expect((court.id, court.name, court.total), (null, '', 80.0));
  });

  test('a full hour offers the next free one, and the search nearby asks for that hour', () {
    final rows = hourRows(board, date: date, now: now);
    expect(nextFreeAfter(rows, 19), 20);
    expect(nextFreeAfter(rows, 20), isNull);
    expect(freeAtParams(date, 9, 9.45, 77.8), {'date': date, 'start': '09:00', 'duration_minutes': 60, 'lat': 9.45, 'lng': 77.8, 'radius': 25});
  });

  test('11 PM ends on the next day', () {
    expect(hourWindow('2026-12-31', 23), (start: '2026-12-31 23:00:00', end: '2027-01-01 00:00:00'));
    expect(hourWindow(date, 9), (start: '$date 09:00:00', end: '$date 10:00:00'));
  });

  testWidgets('the court list shows prices and what stops a court', (tester) async {
    CourtOption? picked;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CourtPicker(courts: courtsFor(board, [18]), chosen: null, onPick: (c) => picked = c)),
    ));
    expect(find.text('Not free at 6 PM'), findsOneWidget);
    expect(find.text('₹700'), findsOneWidget);
    await tester.tap(find.text('Court A'));
    expect(picked, isNull);
    await tester.tap(find.text('Court B'));
    expect(picked?.id, 2);
  });

  testWidgets('a full hour is never a dead end', (tester) async {
    var nearby = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FullHourCard(hour: 19, next: 20, onTakeNext: () {}, onNearby: () => nearby = true)),
    ));
    expect(find.text('7 PM is full here.'), findsOneWidget);
    expect(find.text('Take 8 PM instead'), findsOneWidget);
    await tester.tap(find.text('See venues free at 7 PM'));
    expect(nearby, isTrue);
  });
}
