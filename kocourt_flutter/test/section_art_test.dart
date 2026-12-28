import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/section_art.dart';

void main() {
  test('every section with a drawing has its file', () {
    for (final key in sectionArtKeys) {
      expect(File('assets/sections/$key.svg').existsSync(), isTrue, reason: key);
    }
  });

  test('each shape stays inside its tile and fills most of it', () {
    const size = Size(169, 127);
    for (final key in [...sectionArtKeys, 'unknown']) {
      final b = sectionShape(key, size).getBounds();
      expect(b.left >= -0.01 && b.top >= -0.01 && b.right <= size.width + 0.01 && b.bottom <= size.height + 0.01, isTrue, reason: key);
      expect(b.width * b.height > size.width * size.height * 0.8, isTrue, reason: key);
    }
  });

  test('shapes differ between sections', () {
    const size = Size(169, 127);
    bool inside(String k, Offset p) => sectionShape(k, size).contains(p);
    // The arch is cut at its top corners, the ticket at its side notches.
    expect(inside('venues', const Offset(2, 2)), isFalse);
    expect(inside('sports', const Offset(2, 63)), isFalse);
    expect(inside('sports', const Offset(20, 63)), isTrue);
    // Gopuram steps leave the top corners empty; the hex nut cuts its sides.
    expect(inside('events', const Offset(10, 10)), isFalse);
    expect(inside('home', const Offset(3, 10)), isFalse);
  });
}
