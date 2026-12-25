import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/home_logic.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  final file = File('../kocourt_shared/assets/i18n/player_ta.json');
  final sections = (jsonDecode(file.readAsStringSync()) as Map)['lines'] as Map;
  final tamil = {for (final s in sections.values) ...(s as Map).cast<String, String>()};

  test('every line the app shows through tr() has Tamil', () {
    final call = RegExp(r'''\btr\(\s*(?:'((?:[^'\\]|\\.)*)'|"([^"]*)")''');
    final missing = <String>[];
    for (final root in ['lib', '../kocourt_shared/lib']) {
      for (final f in Directory(root).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final code = f.readAsLinesSync().where((l) => !l.trimLeft().startsWith('//')).join('\n');
        for (final m in call.allMatches(code)) {
          final text = (m[1] ?? m[2]!).replaceAll(r"\'", "'");
          if (!tamil.containsKey(text)) missing.add('${f.path}: $text');
        }
      }
    }
    expect(missing, isEmpty);
  });

  test('sports, time chips and booking states have Tamil too', () {
    final words = [
      for (final c in sportCategories) c.label,
      for (final t in PlayTime.values) playTimeLabel(t),
      for (final s in ['confirmed', 'pending', 'cancelled', 'no_show', 'completed', 'checked_in']) StatusTag.bookingStatusText(s),
      'Morning peak', 'Evening peak', 'All peak hours', 'All day',
      'Nearest', 'Price: Low', 'Price: High', 'Top Rated', 'Near you', 'All venues',
    ];
    expect([for (final w in words) if (!tamil.containsKey(w)) w], isEmpty);
  });
}
