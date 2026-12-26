// The customer app's kind lists must match the server's registry (backend/src/BusinessCategory.php):
// a kind missing here would open the wrong page for a business.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/places/appointment_logic.dart';
import 'package:kocourt/screens/places/class_logic.dart';
import 'package:kocourt/screens/places/places_logic.dart';
import 'package:kocourt/screens/places/visit_logic.dart';
import 'package:kocourt/screens/home/sections_logic.dart';

Map<String, String> serverModels() {
  final src = File('../backend/src/BusinessCategory.php').readAsStringSync();
  final entry = RegExp(r"'([a-z_]+)' => \[\s*'label' => '(?:[^'\\]|\\.)*', 'sector' => '[a-z]+', 'model' => self::([A-Z]+)");
  const models = {
    'SLOT': 'slot',
    'SESSION': 'session',
    'APPOINTMENT': 'appointment',
    'VISIT': 'visit',
    'QUOTE': 'quote',
    'CLASSES': 'class',
    'RENTAL': 'rental',
  };
  return {for (final m in entry.allMatches(src)) m.group(1)!: models[m.group(2)]!};
}

Set<String> withModel(Map<String, String> all, String model) => {
  for (final e in all.entries)
    if (e.value == model) e.key,
};

void main() {
  final all = serverModels();

  test('the registry was read', () => expect(all.length, greaterThan(90)));

  test('each booking method lists exactly the server kinds', () {
    expect(visitKinds.toSet(), withModel(all, 'visit'));
    expect(appointmentKinds.toSet(), withModel(all, 'appointment'));
    expect(classKinds.toSet(), withModel(all, 'class'));
    expect(serviceKinds.toSet(), withModel(all, 'quote'));
    expect(sessionKinds.toSet(), withModel(all, 'session'));
  });

  test('every kind has a short tab word', () {
    for (final e in all.entries) {
      if (e.value == 'slot') continue;
      final word = e.value == 'session' ? kindTab(e.key) : appointmentTab(e.key);
      expect(word, isNot(e.key), reason: e.key);
    }
  });

  test('every section of the menu has a short word', () {
    final src = File('../backend/src/Controllers/ExploreController.php').readAsStringSync();
    final order = RegExp(r"public const ORDER = \[([^\]]*)\]").firstMatch(src)!.group(1)!;
    for (final key in RegExp(r"'([a-z]+)'").allMatches(order).map((m) => m.group(1)!)) {
      expect(sectionTab(key), isNot(key), reason: key);
    }
  });
}
