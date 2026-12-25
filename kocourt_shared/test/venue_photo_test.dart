import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  Widget page(Widget child) => MaterialApp(home: Scaffold(body: SizedBox(width: 200, height: 120, child: child)));

  testWidgets('a venue without a photo says so instead of showing another place', (tester) async {
    await tester.pumpWidget(page(const VenuePhoto(url: null, type: 'shuttle')));
    expect(find.text('Photo coming'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await tester.pumpWidget(page(const VenuePhoto(url: '', type: 'shuttle', label: '')));
    expect(find.text('Photo coming'), findsNothing);
  });
}
