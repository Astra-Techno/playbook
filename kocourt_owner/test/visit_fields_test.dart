import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';
import 'package:kocourt_owner/screens/owner/visit_fields.dart';

void main() {
  test('the bookable home services match the server; electricians wait', () {
    expect(isVisitBusiness('ac_service'), isTrue);
    expect(isVisitBusiness('vehicle_battery'), isTrue);
    expect(isVisitBusiness('electrician'), isTrue);
    expect(isVisitBusiness('salon'), isFalse);
    final setup = {
      'categories': [
        {'key': 'ac_service', 'model': 'visit', 'bookable': true},
        {'key': 'electrician', 'model': 'visit', 'bookable': false},
        {'key': 'salon', 'model': 'appointment', 'bookable': true},
      ],
    };
    expect(visitCategories(setup).map((c) => c['key']), ['ac_service']);
    expect(categoryOf(setup, 'ac_service')?['model'], 'visit');
  });

  test('the visit setup sends visits per window, hours, sorted closed days and distance', () {
    expect(visitSetupFields(perWindow: '2', openTime: '09:00', closeTime: '19:00', closedDays: {3, 0}, areaKm: '8'), {
      'per_window': 2,
      'open_time': '09:00',
      'close_time': '19:00',
      'closed_days': [0, 3],
      'area_km': 8,
    });
    expect(visitSetupFields(perWindow: '', openTime: '09:00', closeTime: '19:00', closedDays: {}, areaKm: '')['area_km'], isNull);
  });

  test('a home service is booked at once and sends its own setup', () {
    final body = setupBody(
      category: 'ac_service',
      capacity: '',
      details: const {},
      fields: const [],
      advancePercent: '25',
      balanceDueDays: '7',
      balanceOnline: false,
      instantBooking: false,
      gstRegistered: false,
      gstin: '',
      visit: visitSetupFields(perWindow: '1', openTime: '09:00', closeTime: '19:00', closedDays: {0}, areaKm: '10'),
    );
    expect(body['instant_booking'], isTrue);
    expect(body['per_window'], 1);
    expect(body['area_km'], 10);
    expect(body.containsKey('at_once'), isFalse);
  });

  test('missing steps name visits per window and the location', () {
    expect(
      missingSteps({
        'ready': ['per_window', 'location', 'menu'],
      }),
      [
        'Say how many visits you can make in each window',
        'Set your location on the map in Edit Venue, so customers know how far you travel',
        'Add at least one service to your menu',
      ],
    );
  });

  test('each bookable kind has jobs to start a menu with', () {
    for (final k in visitKinds) {
      expect(visitMenuSuggestions(k), isNotEmpty, reason: k);
    }
    expect(visitMenuSuggestions('salon'), isEmpty);
  });

  test('free windows and why there are none', () {
    final reply = {
      'windows': [
        {'from': '09:00', 'to': '11:00', 'free': false},
        {'from': '11:00', 'to': '13:00', 'free': true},
      ],
      'closed': null,
    };
    expect(freeWindows(reply), [('11:00', '13:00')]);
    expect(freeWindows(null), isEmpty);
    expect(noWindowsReason(reply), isNull);
    expect(noWindowsReason({'closed': 'closed'}), 'You are closed on this day of the week.');
    expect(noWindowsReason({'closed': 'too_late'}), 'No window left today.');
  });

  test('a phone visit needs a job, a window, an address and a name', () {
    ({Map<String, dynamic>? body, String? error}) v({
      List<int> ids = const [1],
      String? window = '11:00',
      String address = '4, Market Road, Anna Nagar',
      String name = 'Murugan',
      String phone = '',
    }) => phoneVisitBody(date: '2027-01-04', window: window, serviceIds: ids, address: address, name: name, phone: phone, note: '');
    expect(v(ids: []).error, 'Choose a job');
    expect(v(window: null).error, 'Choose an arrival window');
    expect(v(address: 'Home').error, 'Enter the address: house, street and area');
    expect(v(address: 'x' * 201).error, 'Keep the address under 200 characters');
    expect(v(name: '').error, "Enter the customer's name");
    expect(v(phone: '123').error, 'The mobile number has 10 digits');
    final ok = v(address: '  4, Market   Road,\n Anna Nagar ', phone: '98765 43210').body!;
    expect(ok, {
      'date': '2027-01-04',
      'window': '11:00',
      'service_ids': [1],
      'address': '4, Market Road, Anna Nagar',
      'customer_name': 'Murugan',
      'customer_phone': '9876543210',
    });
  });

  test('marks: on the way and done from two hours before, no one home once started', () {
    final v = {'status': 'confirmed', 'start': '2027-01-04 11:00:00', 'attendance': null};
    expect(visitMarksNow(v, DateTime(2027, 1, 4, 8, 30)), isEmpty);
    expect(visitMarksNow(v, DateTime(2027, 1, 4, 9, 0)), ['on_the_way', 'done']);
    expect(visitMarksNow(v, DateTime(2027, 1, 4, 11, 30)), ['on_the_way', 'done', 'no_access']);
    expect(visitMarksNow({...v, 'attendance': 'on_the_way'}, DateTime(2027, 1, 4, 11, 30)), ['done', 'no_access']);
    expect(visitMarksNow({...v, 'attendance': 'no_access'}, DateTime(2027, 1, 4, 11, 30)), ['done']);
    expect(visitMarksNow({...v, 'attendance': 'done'}, DateTime(2027, 1, 4, 11, 30)), isEmpty);
    expect(visitMarksNow({...v, 'status': 'cancelled'}, DateTime(2027, 1, 4, 11, 30)), isEmpty);
    expect(visitMarkWord('on_the_way'), 'On the way');
    expect(visitMarkWord('no_access'), 'No one home');
    expect(visitMarkWord(null), '');
  });

  test('the map link goes to the marked spot, or else searches the address', () {
    expect(visitMapLink({'lat': 9.4545, 'lng': 77.8031, 'address': 'x'}).toString(), 'https://www.google.com/maps/search/?api=1&query=9.4545%2C77.8031');
    expect(visitMapLink({'lat': null, 'address': '4, Market Road'}).queryParameters['query'], '4, Market Road');
  });

  test('urgent jobs today and repeat visits', () {
    final on = visitCareFields(urgentOn: true, minutes: 90, fee: '200', repeatMonths: {6, 3});
    expect(on.body, {'urgent': {'minutes': 90, 'fee': 200}, 'repeat_months': [3, 6]});
    final off = visitCareFields(urgentOn: false, minutes: 90, fee: 'x', repeatMonths: {});
    expect(off.body, {'urgent': null, 'repeat_months': <int>[]});
    expect(visitCareFields(urgentOn: true, minutes: 60, fee: '', repeatMonths: {}).body!['urgent'], {'minutes': 60, 'fee': 0});
    expect(visitCareFields(urgentOn: true, minutes: 60, fee: '5000', repeatMonths: {}).error, 'The urgent charge is ₹0 to ₹2000');
    expect(visitTags({'urgent': true, 'repeat_months': 3}), ['Urgent', 'Every 3 months']);
    expect(visitTags({'urgent': false}), isEmpty);
  });
}
