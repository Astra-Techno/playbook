import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

// A chosen chip is filled navy: its words must be white, or they vanish (the meal chips did).
void main() {
  for (final (name, theme) in [('customer', AppTheme.player), ('business', AppTheme.owner)]) {
    testWidgets('$name app: a chosen chip has white words, an unchosen one dark', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Wrap(children: [
            FilterChip(label: const Text('Lunch'), selected: true, onSelected: (_) {}),
            ChoiceChip(label: const Text('Dinner'), selected: true, onSelected: (_) {}),
            FilterChip(label: const Text('Breakfast'), selected: false, onSelected: (_) {}),
          ]),
        ),
      ));
      Color colour(String words) => DefaultTextStyle.of(tester.element(find.text(words))).style.color!;
      expect(colour('Lunch'), Colors.white);
      expect(colour('Dinner'), Colors.white);
      expect(colour('Breakfast'), isNot(Colors.white));
    });
  }
}
