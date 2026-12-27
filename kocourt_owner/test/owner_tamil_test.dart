import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/owner_copy.dart';
import 'package:kocourt_owner/screens/owner/owner_tamil.dart';
import 'package:kocourt_owner/screens/owner/register_logic.dart';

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

  test('every ot() line in the app has Tamil', () {
    // A quoted English line passed to ot() with no Tamil would stay English for Tamil readers.
    final call = RegExp(r"\bot\(\s*'((?:[^'\\]|\\.)*)'\s*[,)]");
    final missing = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final m in call.allMatches(file.readAsStringSync())) {
        final english = m.group(1)!
            .replaceAll(r"\n", '\n')
            .replaceAll(r"\'", "'")
            .replaceAllMapped(RegExp(r'\\u([0-9A-Fa-f]{4})'), (u) => String.fromCharCode(int.parse(u.group(1)!, radix: 16)));
        if (!ownerTamil.containsKey(english)) missing.add('${file.path}: $english');
      }
    }
    expect(missing, isEmpty);
  });

  test('every Tamil line is filled in', () {
    for (final e in ownerTamil.entries) {
      expect(e.value.trim(), isNotEmpty, reason: e.key);
      expect(e.value, isNot(e.key), reason: 'untranslated: ${e.key}');
    }
  });

  test('days read in the chosen language', () {
    final now = DateTime(2026, 12, 18, 10);
    ownerLanguage.value = 'en';
    expect(otDay(DateTime(2026, 12, 18), now: now), 'Today');
    expect(otDay(DateTime(2026, 12, 23), now: now), 'Wed 23 Dec');
    expect(otDay(DateTime(2026, 12, 18), now: now, relative: false), 'Fri 18 Dec');
    ownerLanguage.value = 'ta';
    expect(otDay(DateTime(2026, 12, 19), now: now), 'நாளை');
    expect(otDay(DateTime(2026, 12, 23), now: now), 'புதன் 23 டிச.');
    expect(otDay(DateTime(2027, 1, 4), now: now), 'திங்கள் 4 ஜன. 2027');
  });

  test('calendar month, weekday letters and short dates follow the language', () {
    final d = DateTime(2026, 12, 18);
    ownerLanguage.value = 'en';
    expect(otMonthYear(d), 'December 2026');
    expect(otShortDate(d), '18 Dec');
    expect(otWeekdayLetters(), ['S', 'M', 'T', 'W', 'T', 'F', 'S']);
    ownerLanguage.value = 'ta';
    expect(otMonthYear(d), 'டிசம்பர் 2026');
    expect(otShortDate(d), '18 டிச.');
    expect(otWeekdayLetters().first, 'ஞா');
    expect(otWeekdayLetters(), hasLength(7));
    expect(otf('to {0}', ['3 PM']), '3 PM வரை');
  });

  test('every sport and amenity shown to owners has a Tamil name', () {
    ownerLanguage.value = 'ta';
    for (final label in ['Football', 'Badminton', 'Tennis', 'Cricket', 'Gym', 'Swimming', 'Boxing', 'Basketball', 'Running', 'Cycling', 'Athletics', 'Parking', 'Floodlights', 'WiFi', 'First Aid']) {
      expect(ot(label), isNot(label), reason: label);
    }
  });

  test('court register lines with a time in them are translated', () {
    ownerLanguage.value = 'ta';
    final now = DateTime(2026, 12, 18, 18, 10);
    final tile = courtTile(
      bookings: [
        {'status': 'confirmed', 'start_time': '2026-12-18 18:00:00', 'end_time': '2026-12-18 19:00:00', 'payment_status': 'paid', 'user_name': 'Arun'},
      ],
      blocks: const [],
      spaceId: null,
      now: now,
    );
    expect(tile.subtitle, '7 PM வரை · செலுத்தப்பட்டது');
    final free = courtTile(
      bookings: [
        {'status': 'confirmed', 'start_time': '2026-12-18 20:00:00', 'end_time': '2026-12-18 21:00:00'},
      ],
      blocks: const [],
      spaceId: null,
      now: now,
    );
    expect(free.subtitle, '8 PM வரை காலி');
  });
}
