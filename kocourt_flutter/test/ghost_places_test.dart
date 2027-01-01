import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/ghost_places.dart';

void main() {
  group('tidyPlaceName', () {
    test('softens names stored in capitals, keeps short initials', () {
      expect(tidyPlaceName('SIVAKASI, TAWKER SPORTS CLUB'), 'Sivakasi, Tawker Sports Club');
      expect(tidyPlaceName('Anso SPORTS ACADEMY'), 'Anso Sports Academy');
      expect(tidyPlaceName('MJ Sports'), 'MJ Sports');
      expect(tidyPlaceName('HAP Sports Trust'), 'HAP Sports Trust');
    });
    test('falls back when there is no name', () {
      expect(tidyPlaceName(null), 'Nearby place');
      expect(tidyPlaceName('  '), 'Nearby place');
    });
  });

  test('distance and its label', () {
    final p = {'lat': '9.45303050', 'lng': '77.79353100'};
    final km = placeDistanceKm(p, 9.4630, 77.7935)!;
    expect(km, closeTo(1.11, 0.02));
    expect(distanceLabel(km), '1.1 km');
    expect(distanceLabel(0.25), '250 m');
    expect(distanceLabel(24.4), '24 km');
    expect(placeDistanceKm({'lat': null}, 9, 77), isNull);
    expect(distanceLabel(null), '');
  });

  test('askedLabel counts the player in', () {
    expect(askedLabel({'request_count': 4}), '4 players asked for it');
    expect(askedLabel({'request_count': 1}), '1 player asked for it');
    expect(askedLabel({'request_count': 0}), 'No one has asked yet');
    expect(askedLabel({'request_count': 1, 'user_requested': true}), 'You asked them to join');
    expect(askedLabel({'request_count': 2, 'user_requested': true}), 'You and 1 other asked');
    expect(askedLabel({'request_count': 5, 'user_requested': true}), 'You and 4 others asked');
  });

  test('placesToShow drops gyms, most asked first, then nearest', () {
    final places = [
      {'id': 1, 'type': 'gym', 'request_count': 9, 'lat': 9.0, 'lng': 77.0},
      {'id': 2, 'type': 'basket', 'request_count': 1, 'lat': 9.5, 'lng': 77.0},
      {'id': 3, 'type': 'other', 'request_count': 1, 'lat': 9.1, 'lng': 77.0},
      {'id': 4, 'type': 'turf', 'request_count': 3, 'lat': 9.9, 'lng': 77.0},
    ];
    expect(placesToShow(places, 9.0, 77.0).map((p) => p['id']), [4, 3, 2]);
  });

  test('placeImageUrl resolves the server photo path', () {
    expect(placeImageUrl({'image_url': '/api/place-photo?ref=x'}, 'https://www.kocourt.com/api'), 'https://www.kocourt.com/api/place-photo?ref=x');
    expect(placeImageUrl({'image_url': '/api/place-photo?ref=x'}, 'http://127.0.0.1:8787/api'), 'http://127.0.0.1:8787/api/place-photo?ref=x');
    expect(placeImageUrl({'image_url': 'https://img/x.jpg'}, 'https://www.kocourt.com/api'), 'https://img/x.jpg');
    expect(placeImageUrl({}, 'https://www.kocourt.com/api'), isNull);
  });

  group('phone numbers', () {
    test('Google formats become ten digits', () {
      expect(indianDigits('+91 95788 52900'), '9578852900');
      expect(indianDigits('095788 52900'), '9578852900');
      expect(indianDigits('9578852900'), '9578852900');
      expect(indianDigits('12345'), isNull);
      expect(placeCallUri('+91 95788 52900').toString(), 'tel:+919578852900');
      expect(placeCallUri(null), isNull);
    });
    test('invite goes to a mobile on WhatsApp, else to a chat the player picks', () {
      expect(inviteUri('+91 95788 52900', 'Anso').toString(), startsWith('https://wa.me/919578852900?text='));
      expect(inviteUri('+91 4562 230 123', 'Anso').toString(), startsWith('https://wa.me/?text='));
      expect(inviteUri(null, 'Anso').toString(), startsWith('https://wa.me/?text='));
      expect(Uri.decodeComponent(inviteUri(null, 'Anso').query), contains('book Anso on KoCourt'));
    });
  });
}
