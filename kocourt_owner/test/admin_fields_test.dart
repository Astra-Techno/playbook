import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/admin/admin_fields.dart';

void main() {
  test('permissions come from /admin/me and are checked by name', () {
    final p = adminPermissions(['view', 'businesses', 7]);
    expect(p, ['view', 'businesses', '7']);
    expect(adminMay(p, 'businesses'), isTrue);
    expect(adminMay(p, 'staff'), isFalse);
    expect(adminPermissions(null), isEmpty);
    expect(adminPermissions('view'), isEmpty);
  });

  test('a reason is 5 to 300 letters', () {
    expect(adminReasonError(' no '), isNotNull);
    expect(adminReasonError('x' * 301), contains('300'));
    expect(adminReasonError('Proof is missing'), isNull);
  });

  test('claims and accounts have plain words', () {
    expect(claimStateWords('pending'), 'To check');
    expect(claimStateWords('rejected'), 'Rejected');
    expect(accountWords({'role_words': 'Customer', 'blocked': true}), 'Customer · Blocked');
    expect(accountWords({'role': 'admin_staff', 'role_words': 'Admin staff'}), 'Admin staff');
  });

  test('the full dashboard is on the live site', () {
    expect(Uri.parse(adminDashboardUrl).host, 'www.kocourt.com');
  });
}
