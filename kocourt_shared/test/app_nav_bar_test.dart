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

  testWidgets('a label too long for its pill drops the icon instead of being cut off', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const long = [
      AppNavItem(icon: Icons.grid_view, label: 'Venuesven'),
      AppNavItem(icon: Icons.event, label: 'Go'),
      AppNavItem(icon: Icons.wallet, label: 'Earnings'),
      AppNavItem(icon: Icons.chat, label: 'Chat'),
      AppNavItem(icon: Icons.person, label: 'Profile'),
    ];
    await tester.pumpWidget(host(long, 0, (_) {}));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.grid_view), findsNothing, reason: 'the pill gives its icon\'s room to the label');
    final text = tester.widget<Text>(find.text('Venuesven'));
    final painter = TextPainter(
      text: TextSpan(text: text.data, style: text.style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    expect(
      painter.width,
      lessThanOrEqualTo(tester.getSize(find.text('Venuesven')).width + 0.5),
      reason: 'the whole label is shown',
    );
    painter.dispose();

    await tester.pumpWidget(host(long, 1, (_) {}));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.event), findsOneWidget, reason: 'a short label keeps its icon');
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
