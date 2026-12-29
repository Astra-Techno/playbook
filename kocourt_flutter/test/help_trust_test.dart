import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/core/lang.dart';
import 'package:kocourt/screens/help/help_logic.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  setUp(() {
    playerLanguage.value = 'en';
    PaymentService.translate = tr;
  });

  test('bookings to ask about: upcoming soonest first, then the last month newest first', () {
    final now = DateTime(2027, 1, 10, 12);
    final rows = [
      {'id': 1, 'start_time': '2027-01-09 18:00:00'},
      {'id': 2, 'start_time': '2027-01-12 07:00:00'},
      {'id': 3, 'start_time': '2027-01-11 19:00:00'},
      {'id': 4, 'start_time': '2026-11-01 18:00:00'},
      {'id': 5, 'start_time': '2027-01-02 18:00:00'},
      {'id': 'x', 'start_time': '2027-01-11 19:00:00'},
      'junk',
    ];
    expect(helpBookings(rows, now).map((b) => b['id']), [3, 2, 1, 5]);
    expect(helpBookings(rows, now, max: 2).map((b) => b['id']), [3, 2]);
  });

  test('topics, refund stages and who wrote', () {
    expect(helpTopics.first, 'refund');
    expect(topicLabel('refund'), 'My refund has not come');
    expect(topicLabel('anything'), 'Something else');
    expect(refundStageLabel('done'), 'Refund in your account');
    expect(refundStageLabel('sent'), 'Refund sent');
    expect(helpSideName('kocourt', 'Smash'), 'KoCourt help');
    expect(helpSideName('business', 'Smash'), 'Smash');
    expect(helpSideName('business', null), 'The place');
    expect(quickAnswers().length, 3);
  });

  test('cancel times read as today, tomorrow or a date', () {
    final now = DateTime(2027, 1, 10, 9);
    expect(cancelWhen('2027-01-10 18:00', now: now), 'Today 6 PM');
    expect(cancelWhen('2027-01-11 07:00', now: now), 'Tomorrow 7 AM');
    expect(cancelWhen('2027-01-16 13:30', now: now), 'Sat 16 Jan 1:30 PM');
    expect(cancelWhen(null), '');
    expect(cancelDay('2027-01-16 13:30', now: now), 'Sat 16 Jan');
    expect(cancelDay('2027-01-10', now: now), 'Today');
    expect(cancelDay('2026-12-25', now: now), 'Fri 25 Dec 2026');
  });

  final cancel = {
    'enabled': true,
    'steps': [
      {'until': '2027-01-11 07:00', 'percent': 100, 'paise': 41416},
      {'until': '2027-01-11 13:00', 'percent': 50, 'paise': 20000},
      {'until': null, 'percent': 0, 'paise': 0},
    ],
    'now': {'percent': 100, 'paise': 41416},
  };

  test('free till the first step', () {
    expect(freeTill(cancel, now: DateTime(2027, 1, 10, 9)), 'Free till Tomorrow 7 AM');
    expect(freeTill({'steps': [{'until': null, 'percent': 0, 'paise': 0}]}), isNull);
  });

  testWidgets('the steps and the ticket line show what comes back', (tester) async {
    final now = DateTime(2027, 1, 10, 9);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ListView(children: [CancelSteps(cancel: cancel, now: now), CancelNowLine(cancel: cancel, now: now)])),
    ));
    expect(find.text('All back'), findsOneWidget);
    expect(find.text('Half back'), findsOneWidget);
    expect(find.text('Nothing back'), findsOneWidget);
    expect(find.text('Till Tomorrow 7 AM'), findsOneWidget);
    expect(find.text('After that'), findsOneWidget);
    expect(find.text('Cancel now and ₹414.16 comes back'), findsOneWidget);
    expect(find.text('Free cancellation ends in 22 hours (Tomorrow 7 AM).'), findsOneWidget);
  });

  testWidgets('far off, the ticket counts days', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CancelNowLine(cancel: cancel, now: DateTime(2027, 1, 1, 9)))));
    expect(find.text('Free cancellation ends in 9 days (Mon 11 Jan 7 AM).'), findsOneWidget);
  });

  testWidgets('in Tamil', (tester) async {
    playerLanguage.value = 'ta';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CancelSteps(cancel: cancel, now: DateTime(2027, 1, 10, 9)))));
    expect(find.text('முழுவதும் திரும்ப'), findsOneWidget);
    expect(find.text('உங்கள் திட்டம் மாறினால்'), findsOneWidget);
    playerLanguage.value = 'en';
  });
}
