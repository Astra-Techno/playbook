import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/customer_help_fields.dart';
import 'package:kocourt_owner/screens/owner/owner_copy.dart';

void main() {
  setUp(() => ownerLanguage.value = 'en');
  tearDown(() => ownerLanguage.value = 'en');

  test('topics, statuses and refund stages read plainly', () {
    expect(helpTopicLabel('refund'), 'Refund has not come');
    expect(helpTopicLabel('nothing'), 'Something else');
    expect(helpStatusLabel('open'), 'Waiting for you');
    expect(helpStatusLabel('answered'), 'Answered');
    expect(helpStatusLabel('solved'), 'Solved');
    expect(helpRefundStage('done'), 'Refund in their account');
    expect(helpRefundStage(null), 'Refund sent to the bank');
  });

  test('who wrote it, as the business sees it', () {
    expect(helpSender('customer', 'Ravi K.'), 'Ravi K.');
    expect(helpSender('customer', ''), 'Customer');
    expect(helpSender('kocourt', null), 'Reservd help');
    expect(helpSender('business', null), 'You');
  });

  test('inbox rows come from chats and skip anything else', () {
    expect(helpRows({'chats': [{'id': 1}, 'x', null, {'id': 2}]}).map((r) => r['id']), [1, 2]);
    expect(helpRows({'other': []}), isEmpty);
    expect(helpRows(null), isEmpty);
  });

  test('in Tamil', () {
    ownerLanguage.value = 'ta';
    expect(helpTopicLabel('refund'), 'பணத்திருப்பம் வரவில்லை');
    expect(helpStatusLabel('open'), isNot('Waiting for you'));
  });
}
