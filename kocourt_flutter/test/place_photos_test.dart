import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/places/place_photos.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  test('photo links: full links stay, server paths get the API host, anything else is no photo', () {
    expect(photoLink('https://cdn.example.com/a.jpg'), 'https://cdn.example.com/a.jpg');
    expect(photoLink('/api/place-photo?ref=places%2Fa', apiBase: 'https://www.kocourt.com/api'), 'https://www.kocourt.com/api/place-photo?ref=places%2Fa');
    expect(photoLink('/api/place-photo?ref=x', apiBase: 'http://127.0.0.1:8787/api'), 'http://127.0.0.1:8787/api/place-photo?ref=x');
    expect(photoLink(null), '');
    expect(photoLink(''), '');
    expect(photoLink('places/abc/photos/def'), '');
  });

  test('a place shows its cover first, then its gallery, once each', () {
    final photos = placePhotos({
      'image_url': 'https://x/cover.jpg',
      'photos': ['https://x/cover.jpg', 'https://x/hall.jpg', {'url': 'https://x/stage.jpg'}, ''],
    });
    expect(photos, ['https://x/cover.jpg', 'https://x/hall.jpg', 'https://x/stage.jpg']);
    expect(placePhotos({'image_url': null}), isEmpty);
  });
}
