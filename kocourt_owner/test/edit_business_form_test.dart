import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';

void main() {
  test('sports venues keep the sports form', () {
    expect(isOtherBusiness('sports'), isFalse);
    expect(isOtherBusiness(null), isFalse);
    expect(isOtherBusiness(''), isFalse);
  });

  test('halls, services, salons, home services and classes get the business form', () {
    for (final kind in ['hall', 'caterer', 'salon', 'ac_service', 'plumber', 'tuition']) {
      expect(isOtherBusiness(kind), isTrue, reason: kind);
    }
  });
}
