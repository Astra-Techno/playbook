import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/matches/create_match_sheet.dart';

void main() {
  test('a new game must start later than now and end after it starts', () {
    final now = DateTime(2026, 12, 3, 20);
    const six = TimeOfDay(hour: 18, minute: 0);
    const seven = TimeOfDay(hour: 19, minute: 0);
    expect(gameTimeProblem(DateTime(2026, 12, 3), six, seven, now), 'Pick a start time that has not passed yet.');
    expect(gameTimeProblem(DateTime(2026, 12, 4), six, seven, now), isNull);
    expect(gameTimeProblem(DateTime(2026, 12, 4), seven, six, now), 'The game must end after it starts.');
  });
}
