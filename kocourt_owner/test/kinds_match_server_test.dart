// The business app's kind lists must match the server's registry (backend/src/BusinessCategory.php):
// a kind missing here would set up as the wrong kind of business.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/appointment_fields.dart';
import 'package:kocourt_owner/screens/owner/class_fields.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';
import 'package:kocourt_owner/screens/owner/visit_fields.dart';

/// Each kind's booking model, read from the PHP registry.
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

  test('every home service has jobs to start its menu', () {
    for (final k in visitKinds) {
      expect(visitMenuSuggestions(k), isNotEmpty, reason: k);
    }
  });
}
