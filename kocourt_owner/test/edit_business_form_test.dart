import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';
import 'package:kocourt_owner/screens/owner/section_look.dart';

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

  test('each kind gets its own icon, an unknown one its category icon', () {
    expect(kindIcon('scissors', 'beauty'), Icons.content_cut);
    expect(kindIcon('no-such-icon', 'beauty'), sectionIcon('beauty'));
    expect(sectionTint('beauty').fg, isNot(sectionTint('sports').fg));
  });
}
