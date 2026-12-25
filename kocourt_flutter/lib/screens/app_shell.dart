import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:kocourt_shared/kocourt_shared.dart';
import 'home/home_screen.dart';
import 'play/play_screen.dart';
import 'bookings/bookings_screen.dart';
import 'profile/profile_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _currentIndex = 0;
  bool _navVisible = true;
  Timer? _navTimer;

  // The ids stay English so tests and screen readers' stable ids don't move with the language.
  static List<AppNavItem> get _navItems => [
        AppNavItem(icon: AppIcons.compass, label: tr('Explore'), id: 'explore'),
        AppNavItem(icon: AppIcons.users, label: tr('Play'), id: 'play'),
        AppNavItem(icon: AppIcons.calendarDays, label: tr('Bookings'), id: 'bookings'),
        AppNavItem(icon: AppIcons.user, label: tr('Profile'), id: 'profile'),
      ];

  void _setNav(bool visible) {
    if (visible != _navVisible && mounted) setState(() => _navVisible = visible);
  }

  /// Like Facebook: hide while the page scrolls down, show on scroll up or when scrolling stops.
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is UserScrollNotification) {
      _navTimer?.cancel();
      if (n.direction == ScrollDirection.reverse) _setNav(false);
      if (n.direction == ScrollDirection.forward) _setNav(true);
      // Flutter sends direction idle right after ScrollEndNotification;
      // cancelling without re-arming left the nav hidden for good.
      if (n.direction == ScrollDirection.idle) _showNavSoon();
    } else if (n is ScrollEndNotification) {
      _showNavSoon();
    }
    return false;
  }

  void _showNavSoon() {
    _navTimer?.cancel();
    _navTimer = Timer(const Duration(milliseconds: 450), () => _setNav(true));
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabMotion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: AnimatedSwitcher(
          duration: tabMotion,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, ?current],
          ),
          child: KeyedSubtree(
            key: ValueKey(_currentIndex),
            child: const [
              HomeScreen(),
              PlayScreen(),
              BookingsScreen(),
              ProfileScreen(),
            ][_currentIndex],
          ),
        ),
      ),
      extendBody: true,
      bottomNavigationBar: AnimatedSlide(
        offset: _navVisible ? Offset.zero : const Offset(0, 1.6),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: AppNavBar(
          items: _navItems,
          currentIndex: _currentIndex,
          onTap: (index) => setState(() {
            _currentIndex = index;
            _navVisible = true;
          }),
        ),
      ),
    );
  }
}
