import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/sections_logic.dart';
import 'package:kocourt/screens/places/visit_logic.dart';
import 'package:kocourt/screens/places/visit_pin_screen.dart' show mapsOn;

void main() {
  test('the home services match the server, electricians included', () {
    expect(isVisitBusiness('ac_service'), isTrue);
    expect(isVisitBusiness('electrician'), isTrue);
    expect(isVisitBusiness('salon'), isFalse);
    final reply = {
      'categories': [
        {'key': 'plumber', 'model': 'visit', 'bookable': true},
        {'key': 'pest_control', 'model': 'visit', 'bookable': false},
        {'key': 'salon', 'model': 'appointment', 'bookable': true},
      ],
    };
    expect(visitKindsOf(reply).map((k) => k['key']), ['plumber']);
  });

  test('windows and why a day has none', () {
    final reply = {
      'windows': [
        {'from': '09:00', 'to': '11:00', 'free': false},
        {'from': '11:00', 'to': '13:00', 'free': true},
      ],
      'closed': null,
    };
    expect(windowsOf(reply).map((w) => '${w.from}-${w.to}-${w.free}'), ['09:00-11:00-false', '11:00-13:00-true']);
    expect(noWindowsReason(reply), isNull);
    expect(noWindowsReason({'windows': [], 'closed': 'closed'}), 'They do not work on this day of the week. Pick another day.');
    expect(noWindowsReason({'windows': [], 'closed': 'too_late'}), 'No window left today. Try tomorrow.');
    expect(
      noWindowsReason({
        'windows': [
          {'from': '09:00', 'to': '11:00', 'free': false},
        ],
        'closed': null,
      }),
      'Fully booked on this day. Pick another day.',
    );
    expect(noWindowsReason(null), isNull);
  });

  test('how far, as the server measures it', () {
    expect(kmBetween(9.46, 77.80, 9.4545, 77.8031), closeTo(0.70, 0.05));
    final near = reach(fromLat: '9.46', fromLng: 77.8, lat: 9.4545, lng: 77.8031, areaKm: 8);
    expect(near.km, 0.7);
    expect(near.inArea, isTrue);
    expect(reachLine(near, 8), '0.7 km from them');
    final far = reach(fromLat: 9.46, fromLng: 77.8, lat: 9.60, lng: 77.80, areaKm: 8);
    expect(far.inArea, isFalse);
    expect(reachLine(far, 8), '15.6 km away. They travel up to 8 km.');
    expect(reach(fromLat: null, fromLng: null, lat: 9.6, lng: 77.8, areaKm: 8).inArea, isTrue);
    expect(reachLine(reach(lat: null, lng: null), 8), '');
  });

  test('the address and the booking body', () {
    expect(addressError('Home'), 'Enter the address: house, street and area');
    expect(addressError('x' * 201), 'Keep the address under 200 characters');
    expect(addressError('12, Gandhi Street, Anna Nagar'), isNull);
    expect(
      visitBookBody(
        day: DateTime(2026, 12, 28),
        window: '11:00',
        serviceIds: [3, 1],
        address: ' 12,  Gandhi Street,\n Anna Nagar ',
        lat: 9.45,
        lng: 77.8,
        note: ' 2nd floor ',
      ),
      {
        'date': '2026-12-28',
        'window': '11:00',
        'service_ids': [3, 1],
        'address': '12, Gandhi Street, Anna Nagar',
        'lat': 9.45,
        'lng': 77.8,
        'note': '2nd floor',
      },
    );
  });

  test('what a visit says on its card and page', () {
    final now = DateTime(2026, 12, 25, 10);
    final v = {'status': 'confirmed', 'start': '2026-12-28 11:00:00', 'end': '2026-12-28 13:00:00', 'services': 'AC service', 'total': 599, 'attendance': null};
    expect(visitState(v, now: now), 'Booked');
    expect(visitState({...v, 'attendance': 'on_the_way'}, now: now), 'On the way');
    expect(visitState({...v, 'attendance': 'done'}, now: now), 'Done');
    expect(visitState({...v, 'attendance': 'no_access'}, now: now), 'Missed');
    expect(visitState({...v, 'status': 'cancelled'}, now: now), 'Cancelled');
    expect(visitState(v, now: DateTime(2026, 12, 29)), 'Past');
    expect(visitWhen(v, now: now), 'Mon 28 Dec · 11 AM–1 PM');
    expect(visitLine(v), 'AC service · ₹599 · pay after the work');
    expect(visitLine({...v, 'attendance': 'done'}), 'AC service · ₹599');
    final row = {
      'id': 5,
      'type': 'visit',
      'court_name': 'Cool Air',
      'category': 'ac_service',
      'start_time': 'a',
      'end_time': 'b',
      'event_type': 'AC service',
      'total_price': '599.00',
      'status': 'confirmed',
    };
    expect(isVisitRow(row), isTrue);
    expect(visitFromBooking(row)['total'], 599);
    expect(visitFromBooking(row)['place'], 'Cool Air');
    expect(visitFromBooking(row)['category'], 'ac_service');
  });

  test('Upcoming shows a visit by its arrival window, and when they are on the way', () {
    final item = {
      'kind': 'visit',
      'visit_id': 7,
      'venue': 'Cool Air',
      'start': '2026-12-28 11:00:00',
      'end': '2026-12-28 13:00:00',
      'services': 'AC service',
      'total': 599,
      'attendance': null,
    };
    final card = upcomingCard(item, now: DateTime(2026, 12, 25, 10));
    expect(card.title, 'Cool Air');
    expect(card.line, 'arrives 11 AM–1 PM · AC service · ₹599 after the work');
    expect(card.route, '/visits/7');
    expect(card.urgent, isFalse);
    final coming = upcomingCard({...item, 'attendance': 'on_the_way'}, now: DateTime(2026, 12, 28, 11, 10));
    expect(coming.top, 'On the way now');
    expect(coming.urgent, isTrue);
  });

  test('the confirm sheet says where the spot came from', () {
    expect(spotWord('home', set: false), 'Where are you? Use your current location.');
    expect(spotWord('home', set: true), 'The area you chose on Home');
    expect(spotWord('gps', set: true), 'Your current location');
    expect(spotWord('map', set: true), 'The spot you pinned on the map');
  });

  test('maps are off unless the build has a Maps key', () {
    expect(mapsOn, isFalse);
  });

  test('urgent visits today, and repeat visits', () {
    final reply = {'urgent': {'start': '2027-01-06 14:07:00', 'minutes': 90, 'fee': 200, 'free': true}, 'repeat_months': [3, 6]};
    expect(urgentOf(reply)!['minutes'], 90);
    expect(urgentOf({'urgent': null}), isNull);
    expect(repeatsOffered(reply), [3, 6]);
    expect(urgentLine({'minutes': 90}), 'As soon as possible, within 1 h 30 min');
    expect(urgentLine({'minutes': 60}), 'As soon as possible, within 1 h');
    expect(urgentFeeLine({'fee': 200}), '+ ₹200 urgent charge');
    expect(urgentFeeLine({'fee': 0}), '');
    expect(repeatWord(null), 'Just once');
    expect(repeatWord(6), 'Every 6 months');
    final body = visitBookBody(day: DateTime(2027, 1, 6), window: '', serviceIds: [1], address: '12 Car Street', lat: 9.4, lng: 77.8, urgent: true, repeatMonths: 3);
    expect(body['urgent'], true);
    expect(body.containsKey('window'), isFalse);
    expect(body['repeat_months'], 3);
    final plain = visitBookBody(day: DateTime(2027, 1, 6), window: '10:00', serviceIds: [1], address: '12 Car Street', lat: 9.4, lng: 77.8);
    expect(plain['window'], '10:00');
    expect(plain.containsKey('urgent') || plain.containsKey('repeat_months'), isFalse);
  });
}
