import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner/owner_dashboard_screen.dart';
import 'owner/owner_bookings_screen.dart';
import 'owner/owner_earnings_screen.dart';
import 'chat/chat_threads_screen.dart';
import 'profile/owner_profile_screen.dart';
import 'owner/owner_copy.dart';

class OwnerAppShell extends StatefulWidget {
  const OwnerAppShell({super.key});

  @override
  State<OwnerAppShell> createState() => _OwnerAppShellState();
}

class _OwnerAppShellState extends State<OwnerAppShell> {
  int _currentIndex = 0;
  // The tabs visited before this one, so back steps through them and only closes the app from the first.
  final List<int> _visited = [];

  void _openTab(int index) {
    if (index == _currentIndex) return;
    _visited.remove(index);
    if (index == 0) {
      _visited.clear();
    } else {
      _visited.add(_currentIndex);
    }
    _currentIndex = index;
  }

  static const _tabs = [
    (AppIcons.layoutGrid, 'venues'),
    (AppIcons.calendarDays, 'bookings'),
    (AppIcons.wallet, 'earnings'),
    (AppIcons.messageCircle, 'chat'),
    (AppIcons.user, 'profile'),
  ];

  @override
  void initState() {
    super.initState();
    loadOwnerLanguage();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _currentIndex = _visited.isEmpty ? 0 : _visited.removeLast());
      },
      child: Scaffold(
      // Rebuilt when the owner switches language, so open tabs redraw in it.
      body: ValueListenableBuilder<String>(
        valueListenable: ownerLanguage,
        builder: (context, language, _) => IndexedStack(
          index: _currentIndex,
          children: [
            // ignore: prefer_const_constructors
            OwnerDashboardScreen(),
            OwnerBookingsScreen(active: _currentIndex == 1),
            OwnerEarningsScreen(active: _currentIndex == 2),
            ChatThreadsScreen(active: _currentIndex == 3),
            // ignore: prefer_const_constructors
            OwnerProfileScreen(),
          ],
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder<String>(
        valueListenable: ownerLanguage,
        builder: (context, language, _) => AppNavBar(
          // The same bar as the customer app: the open tab in purple, no pill.
          pill: false,
          currentIndex: _currentIndex,
          onTap: (index) => setState(() => _openTab(index)),
          items: [
            for (var i = 0; i < _tabs.length; i++)
              AppNavItem(
                icon: _tabs[i].$1,
                id: _tabs[i].$2,
                label: ownerPhrase(language, _tabs[i].$2),
                semanticLabel: ownerTabLabel(language, _tabs[i].$2, selected: i == _currentIndex),
              ),
          ],
        ),
      ),
    ),
    );
  }
}
