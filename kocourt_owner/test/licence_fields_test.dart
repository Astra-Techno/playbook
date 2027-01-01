import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/licence_fields.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';

void main() {
  final today = DateTime(2027, 1, 10);

  (Map<String, String>?, String?) body({
    String number = 'tnelb/ec  1234',
    String holder = 'S. Murugan',
    String by = 'Tamil Nadu Electrical Licensing Board',
    DateTime? until,
    bool noEnd = false,
    bool photo = true,
  }) => licenceBody(
    number: number,
    holderName: holder,
    issuedBy: by,
    validUntil: until ?? DateTime(2028, 3, 31),
    noEndDate: noEnd,
    hasPhoto: photo,
    today: today,
  );

  test('the form sends what the server expects', () {
    expect(body().$1, {
      'number': 'TNELB/EC 1234',
      'holder_name': 'S. Murugan',
      'issued_by': 'Tamil Nadu Electrical Licensing Board',
      'valid_until': '2028-03-31',
    });
    expect(body(noEnd: true).$1?['no_end_date'], 'true');
    expect(body(noEnd: true).$1?.containsKey('valid_until'), isFalse);
    expect(body(until: today).$2, isNull, reason: 'one ending today is still good');
  });

  test('what to fix, in the order the form shows it', () {
    expect(body(number: '').$2, 'Enter the licence or registration number');
    expect(body(number: 'AB#1').$2, startsWith('Enter the number as it is'));
    expect(body(holder: 'S').$2, 'Enter the name on the certificate');
    expect(body(by: ' ').$2, 'Say who issued it');
    expect(
      licenceBody(number: 'EC 1', holderName: 'S. M', issuedBy: 'Board', validUntil: null, noEndDate: false, hasPhoto: true, today: today).$2,
      startsWith('Choose the date'),
    );
    expect(body(until: DateTime(2027, 1, 9)).$2, startsWith('This licence has already run out'));
    expect(body(photo: false).$2, 'Add a photo of the certificate');
  });

  test('where the check stands, in words', () {
    expect(licenceTitle('none'), 'Send your licence');
    expect(licenceTitle('pending'), 'Waiting for KoCourt to check your licence');
    expect(licenceTitle('approved'), 'Licence checked');
    final approved = {
      'state': 'approved',
      'approved': {'valid_until': '2028-03-31'},
    };
    expect(licenceLine(approved), 'Customers can find you. Valid until {0}.');
    expect(licenceUntil(approved), '31 Mar 2028');
    expect(
      licenceLine({
        'state': 'approved',
        'approved': {'valid_until': null},
      }),
      'Customers can find you. It has no end date.',
    );
    expect(licenceUntil({'state': 'none'}), '');
    expect(licenceFormFirst({'state': 'none'}) && licenceFormFirst({'state': 'rejected'}) && licenceFormFirst({'state': 'expired'}), isTrue);
    expect(licenceFormFirst({'state': 'pending'}) || licenceFormFirst({'state': 'approved'}), isFalse);
    expect(licenceCleared({'cleared': true}) && !licenceCleared({'cleared': false}) && !licenceCleared(null), isTrue);
  });

  test('setup says what the licence step needs', () {
    expect(
      missingSteps({
        'ready': ['licence'],
      }),
      ['Send your licence for KoCourt to check'],
    );
    expect(
      missingSteps({
        'ready': ['licence', 'menu'],
        'licence': {'state': 'pending'},
      }),
      ['KoCourt is checking your licence (up to two working days)', 'Add at least one service to your menu'],
    );
  });
}
