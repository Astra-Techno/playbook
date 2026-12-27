import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/core/lang.dart';
import 'package:kocourt/core/tamil.dart';

void main() {
  tearDown(() => playerLanguage.value = 'en');

  test('English stays English', () {
    playerLanguage.value = 'en';
    expect(tr('Find a court'), 'Find a court');
    expect(trf('Book {0}', ['6 PM']), 'Book 6 PM');
  });

  test('Tamil uses the table and falls back to English', () {
    playerLanguage.value = 'ta';
    expect(tr('Find a court'), 'கோர்ட்டைத் தேடு');
    expect(tr('Not in the table'), 'Not in the table');
    expect(trf('Book {0}', ['6 PM']), '6 PM முன்பதிவு செய்');
  });

  test('a label from the server prefers its Tamil', () {
    playerLanguage.value = 'ta';
    expect(trLabel({'label': 'Halls', 'label_ta': 'மண்டபங்கள்'}), 'மண்டபங்கள்');
    expect(trLabel({'label': 'Gyms'}), 'ஜிம்கள்');
    playerLanguage.value = 'en';
    expect(trLabel({'label': 'Halls', 'label_ta': 'மண்டபங்கள்'}), 'Halls');
  });

  test('every tr() and trf() line in the app has Tamil', () {
    // A quoted English line with no Tamil would stay English for Tamil readers.
    final call = RegExp(r"\btrf?\(\s*'((?:[^'\\]|\\.)*)'\s*[,)]");
    final missing = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.endsWith('tamil.dart') || file.path.endsWith('lang.dart')) continue;
      for (final m in call.allMatches(file.readAsStringSync())) {
        final english = m.group(1)!
            .replaceAll(r'\n', '\n')
            .replaceAll(r"\'", "'")
            .replaceAll(r'\$', r'$')
            .replaceAllMapped(RegExp(r'\\u\{([0-9A-Fa-f]+)\}|\\u([0-9A-Fa-f]{4})'), (u) => String.fromCharCode(int.parse(u.group(1) ?? u.group(2)!, radix: 16)));
        if (!playerTamil.containsKey(english)) missing.add('${file.path}: $english');
      }
    }
    expect(missing, isEmpty);
  });

  test('every Tamil line is filled in and keeps its placeholders', () {
    final slot = RegExp(r'\{\d\}');
    for (final e in playerTamil.entries) {
      expect(e.value.trim(), isNotEmpty, reason: e.key);
      for (final s in slot.allMatches(e.value)) {
        expect(e.key, contains(s.group(0)), reason: 'unknown ${s.group(0)} in Tamil for: ${e.key}');
      }
    }
  });
}
