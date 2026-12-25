import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/places/licence_badge.dart';

void main() {
  test('a checked licence shows what the customer can check', () {
    expect(
      licenceBadgeLine({
        'checked': true,
        'number': 'EC 4471',
        'holder_name': 'S. Murugan',
        'issued_by': 'Tamil Nadu Electrical Licensing Board',
        'valid_until': '2028-06-30',
      }),
      'No. EC 4471 · S. Murugan · Tamil Nadu Electrical Licensing Board · valid until 30 Jun 2028',
    );
    expect(
      licenceBadgeLine({'checked': true, 'number': 'TNMC 1', 'holder_name': 'Dr. Anitha', 'issued_by': 'Tamil Nadu Medical Council', 'valid_until': null}),
      'No. TNMC 1 · Dr. Anitha · Tamil Nadu Medical Council',
    );
  });

  test('nothing for a business without one', () {
    expect(licenceBadgeLine(null), isNull);
    expect(licenceBadgeLine({'number': 'X'}), isNull);
  });
}
