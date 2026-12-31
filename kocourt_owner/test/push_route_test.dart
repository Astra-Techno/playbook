import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/core/push.dart';

void main() {
  test('a booking or cancellation opens that business calendar', () {
    expect(ownerNoticeRoute({'type': 'booking', 'court_id': '7', 'booking_id': '3'}), '/venues/7/calendar');
    expect(ownerNoticeRoute({'type': 'cancellation', 'court_id': 7}), '/venues/7/calendar');
    expect(ownerNoticeRoute({'type': 'booking'}), '/venues');
    expect(ownerNoticeRoute({'type': 'checkin', 'court_id': '7', 'booking_id': '31'}), '/booking/31', reason: '"Did Raju come?" opens that booking');
    expect(ownerNoticeRoute({'type': 'checkin', 'court_id': '7'}), '/venues/7/calendar', reason: 'several at one time: the calendar');
    expect(ownerNoticeRoute({'type': 'owner_day', 'court_id': '7'}), '/venues/7/calendar');
  });

  test('chats open the conversation', () {
    expect(ownerNoticeRoute({'type': 'message', 'booking_id': '12'}), '/chat/12');
    expect(ownerNoticeRoute({'type': 'message'}), '/messages');
    expect(ownerNoticeRoute({'type': 'help', 'help_id': '5'}), '/help/5');
  });

  test('members, events and payment alerts', () {
    expect(ownerNoticeRoute({'type': 'membership', 'court_id': '2'}), '/venues/2/members');
    expect(ownerNoticeRoute({'type': 'tournament', 'tournament_id': '9'}), '/events/9');
    expect(ownerNoticeRoute({'type': 'tournament'}), '/events');
    expect(ownerNoticeRoute({'type': 'payment_alert', 'order_id': 'x'}), '/admin');
  });

  test('everything else about a business opens the business', () {
    for (final type in ['review', 'enquiry', 'appointment', 'visit', 'class', 'licence', 'business_changes']) {
      expect(ownerNoticeRoute({'type': type, 'court_id': '4'}), '/venues/4', reason: type);
    }
    expect(ownerNoticeRoute({'type': 'info'}), '/notifications');
  });
}
