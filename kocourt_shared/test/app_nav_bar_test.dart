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

  testWidgets('every tab shows its name, and taps switch tabs', (tester) async {
    var tapped = -1;
    await tester.pumpWidget(host(items, 0, (i) => tapped = i));
    for (final item in items) {
      expect(find.text(item.label), findsOneWidget, reason: '${item.label} is labelled');
    }

    await tester.tap(find.text('Bookings'));
    expect(tapped, 2);

    tapped = -1;
    await tester.tap(find.byIcon(Icons.explore));
    expect(tapped, -1, reason: 'tapping the open tab does nothing');
  });

  testWidgets('each tab is at least 48 px wide and tall to tap', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const five = [...items, AppNavItem(icon: Icons.chat, label: 'Chat')];
    await tester.pumpWidget(host(five, 0, (_) {}));
    for (final item in five) {
      final size = tester.getSize(find.ancestor(of: find.text(item.label), matching: find.byType(GestureDetector)).first);
      expect(size.width, greaterThanOrEqualTo(48), reason: item.label);
      expect(size.height, greaterThanOrEqualTo(48), reason: item.label);
    }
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

  testWidgets('a tab keeps its test id when its label is translated', (tester) async {
    const tamil = [
      AppNavItem(icon: Icons.grid_view, label: 'அரங்கங்கள்', id: 'venues'),
      AppNavItem(icon: Icons.event, label: 'Bookings'),
    ];
    await tester.pumpWidget(host(tamil, 0, (_) {}));
    final ids = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .map((s) => s.properties.identifier)
        .whereType<String>()
        .toList();
    expect(ids, containsAll(['nav_venues', 'nav_bookings']));
  });
}
