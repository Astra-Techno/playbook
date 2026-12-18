import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/owner_copy.dart';
import 'package:kocourt_owner/screens/owner/owner_tamil.dart';

void main() {
  tearDown(() => ownerLanguage.value = 'en');

  test('English stays English', () {
    ownerLanguage.value = 'en';
    expect(ot('Add booking'), 'Add booking');
  });

  test('Tamil uses the table and falls back to English', () {
    ownerLanguage.value = 'ta';
    expect(ot('Add booking'), 'முன்பதிவு சேர்');
    expect(ot('Not in the table'), 'Not in the table');
  });

  test('every Tamil line is filled in', () {
    for (final e in ownerTamil.entries) {
      expect(e.value.trim(), isNotEmpty, reason: e.key);
      expect(e.value, isNot(e.key), reason: 'untranslated: ${e.key}');
    }
  });
}
