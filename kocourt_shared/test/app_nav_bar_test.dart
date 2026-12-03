import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  Widget host(List<AppNavItem> items, int current, ValueChanged<int> onTap) => MaterialApp(
        theme: AppTheme.player,
        home: Scaffold(bottomNavigationBar: AppNavBar(items: items, currentIndex: current, onTap: onTap)),
      );

  const items = [
    AppNavItem(icon: Icons.explore, label: 'Explore'),
    AppNavItem(icon: Icons.people, label: 'Play'),
    AppNavItem(icon: Icons.event, label: 'Bookings'),
    AppNavItem(icon: Icons.person, label: 'Profile'),
  ];

  testWidgets('only the chosen tab shows its label, and taps switch tabs', (tester) async {
    var tapped = -1;
    await tester.pumpWidget(host(items, 0, (i) => tapped = i));
    expect(find.text('Explore'), findsOneWidget);
    expect(find.text('Bookings'), findsNothing);

    await tester.tap(find.byIcon(Icons.event));
    expect(tapped, 2);

    tapped = -1;
    await tester.tap(find.byIcon(Icons.explore));
    expect(tapped, -1, reason: 'tapping the open tab does nothing');
  });

  testWidgets('a long Tamil label fits a narrow phone without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const tamil = [
      AppNavItem(icon: Icons.grid_view, label: 'மைதானங்கள்'),
      AppNavItem(icon: Icons.event, label: 'முன்பதிவுகள்'),
      AppNavItem(icon: Icons.wallet, label: 'வருமானம்'),
      AppNavItem(icon: Icons.chat, label: 'அரட்டை'),
      AppNavItem(icon: Icons.person, label: 'சுயவிவரம்'),
    ];
    for (var i = 0; i < tamil.length; i++) {
      await tester.pumpWidget(host(tamil, i, (_) {}));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
