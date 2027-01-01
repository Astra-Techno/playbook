import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:kocourt_owner/core/new_orders.dart';
import 'package:kocourt_owner/core/push.dart';
import 'package:kocourt_owner/screens/owner/owner_copy.dart';

void main() {
  tearDown(() => ownerLanguage.value = 'en');

  test('every new notice pops up but group chat lines', () {
    final rows = [
      {'id': 5, 'type': 'booking', 'title': 'New booking'},
      {'id': 6, 'type': 'chat', 'title': 'Ravi in Saturday game'},
      {'id': 7, 'type': 'enquiry', 'title': 'New enquiry: Wedding'},
      'not a row',
    ];
    expect(popupNotices(rows).map((r) => r['id']), [5, 7]);
  });

  test('the last seen id only moves forward', () {
    expect(newestId([{'id': 9}, {'id': '12'}, {'id': 3}], 10), 12);
    expect(newestId([], 10), 10);
    expect(newestId([{'id': 4}], 10), 10);
  });

  test('a rush reads as one line on the phone', () {
    expect(noticesSummary([{'title': 'New booking'}]), 'New booking');
    expect(noticesSummary([{'title': 'a'}, {'title': 'b'}, {'title': 'c'}, {'title': 'd'}]), '4 new for your business');
    ownerLanguage.value = 'ta';
    expect(noticesSummary([{'title': 'a'}, {'title': 'b'}]), 'உங்கள் வணிகத்துக்கு 2 புதியவை');
  });

  test('View opens what the notice is about', () {
    expect(ownerNoticeRoute({'type': 'booking', 'court_id': 14}), '/venues/14/calendar');
    expect(ownerNoticeRoute({'type': 'enquiry', 'court_id': '9'}), '/venues/9');
    expect(ownerNoticeRoute({'type': 'help', 'help_id': '3'}), '/help/3');
  });

  testWidgets('the popup shows the newest notice, how many more, and closes', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <String>[];
    final orders = NewOrders(auth: AuthProvider(), openRoute: opened.add);
    await tester.pumpWidget(MaterialApp(home: NewOrderBanner(orders: orders, child: const Scaffold())));
    expect(find.byKey(const ValueKey('new_order_banner')), findsNothing);

    orders.showing.addAll([
      {'id': 1, 'type': 'booking', 'title': 'New booking', 'body': 'Ravi booked Court 1', 'court_id': 3},
      {'id': 2, 'type': 'enquiry', 'title': 'New enquiry: Wedding with a very long name that has to be cut', 'body': 'Priya asks for 3 Feb, 400 guests, food and decoration, please call back soon', 'court_id': 3},
    ]);
    orders.dismiss();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new_order_banner')), findsNothing);

    orders.showing.addAll([
      {'id': 1, 'type': 'booking', 'title': 'New booking', 'body': 'Ravi booked Court 1', 'court_id': 3},
      {'id': 2, 'type': 'enquiry', 'title': 'New enquiry: Wedding with a very long name that has to be cut', 'body': 'Priya asks for 3 Feb, 400 guests, food and decoration, please call back soon', 'court_id': 3},
    ]);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    orders.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.textContaining('New enquiry: Wedding'), findsOneWidget);
    expect(find.text('+1 more'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('new_order_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new_order_banner')), findsNothing);
    expect(opened, isEmpty);
  });
}
