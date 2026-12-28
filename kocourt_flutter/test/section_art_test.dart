import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/section_art.dart';

void main() {
  test('every section with a drawing has its file, square and small', () {
    for (final key in sectionArtKeys) {
      final f = File('assets/sections/$key.svg');
      expect(f.existsSync(), isTrue, reason: key);
      final svg = f.readAsStringSync();
      expect(svg.contains('width="256" height="256"'), isTrue, reason: '$key is square');
      expect(f.lengthSync() < 12000, isTrue, reason: '$key stays small');
    }
  });
}
