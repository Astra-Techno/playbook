import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/home/for_you.dart';

void main() {
  test('the greeting follows the time of day and uses the first name', () {
    expect(greetingFor(DateTime(2026, 1, 1, 8), 'Ravi'), 'Good morning, Ravi');
    expect(greetingFor(DateTime(2026, 1, 1, 13), 'Ravi'), 'Good afternoon, Ravi');
    expect(greetingFor(DateTime(2026, 1, 1, 19), 'Ravi'), 'Good evening, Ravi');
    expect(greetingFor(DateTime(2026, 1, 1, 19), '  '), 'Good evening');
  });
}
