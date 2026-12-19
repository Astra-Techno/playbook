import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/help/help_content.dart';

void main() {
  test('every help line reads in English and Tamil', () {
    for (final t in helpTopics) {
      for (final line in [t.title, t.summary, for (final s in t.sections) ...[s.title, ...s.lines]]) {
        expect(line.en.trim(), isNotEmpty);
        expect(line.ta.trim(), isNotEmpty, reason: line.en);
        expect(line.ta, isNot(line.en), reason: 'untranslated: ${line.en}');
      }
    }
  });

  test('topics are found by id', () {
    expect(helpTopic('setup')?.sections, isNotEmpty);
    expect(helpTopic('first-week'), isNotNull);
    expect(helpTopic('nope'), isNull);
    expect(helpTopics.map((t) => t.id).toSet(), hasLength(helpTopics.length));
  });

  test('the setup guide covers the six questions', () {
    final six = helpTopic('setup')!.sections.firstWhere((s) => s.title.en.startsWith('3.'));
    expect(six.lines.where((l) => l.en.endsWith('?') || l.en.contains('?')).length, greaterThanOrEqualTo(6));
  });
}
