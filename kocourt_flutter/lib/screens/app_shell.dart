import 'dart:async';
import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'home/home_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'bookings/bookings_screen.dart';
import 'chat/messages_screen.dart';
import 'profile/profile_screen.dart';
import 'search/search_screen.dart';
import '../core/lang.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _currentIndex = 0;
  // The tabs visited before this one, so back steps through them and only closes the app from Home.
  final List<int> _visited = [];
  bool _navVisible = true;
  Timer? _navTimer;

  // A getter, so the tab names follow the chosen language.
  List<AppNavItem> get _navItems => [
    // Home keeps the id 'explore' so tests that tap nav_explore still find it.
    AppNavItem(icon: Icons.home_outlined, label: tr('Home'), id: 'explore'),
    AppNavItem(icon: AppIcons.calendarDays, label: tr('Bookings')),
    AppNavItem(icon: AppIcons.search, label: tr('Search')),
    AppNavItem(icon: AppIcons.messageCircle, label: tr('Chats')),
    AppNavItem(icon: AppIcons.user, label: tr('Profile')),
  ];

  void _setNav(bool visible) {
    if (visible != _navVisible && mounted) setState(() => _navVisible = visible);
  }

  /// Like the big booking apps: hide while the page scrolls down, show again on scrolling up,
  /// when scrolling stops, and always near the top. Uses every scroll movement (drag, fling,
  /// wheel), not only the start of a drag, so it works the same on every phone.
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      _navTimer?.cancel();
      if (n.metrics.pixels <= 80) {
        _setNav(true);
      } else if (delta > 2) {
        _setNav(false);
        _showNavSoon(); // scrolling stopped: show it again
      } else if (delta < -2) {
        _setNav(true);
      } else {
        _showNavSoon();
      }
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
    // A new language redraws the shell, and the open tab with it (its key changes).
    return ValueListenableBuilder<String>(
      valueListenable: playerLanguage,
      builder: (context, language, _) => _shell(context, language),
    );
  }

  Widget _shell(BuildContext context, String language) {
    final tabMotion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          _currentIndex = _visited.isEmpty ? 0 : _visited.removeLast();
          _navVisible = true;
        });
      },
      child: Scaffold(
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
            key: ValueKey('$_currentIndex-$language'),
            child: [
              const HomeScreen(),
              const BookingsScreen(),
              const SearchScreen(asTab: true),
              context.watch<AuthProvider>().isLoggedIn ? const MessagesScreen() : const _SignInToChat(),
              const ProfileScreen(),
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
          pill: false,
          onTap: (index) => setState(() {
            if (index != _currentIndex) {
              _visited.remove(index);
              if (index == 0) {
                _visited.clear();
              } else {
                _visited.add(_currentIndex);
              }
            }
            _currentIndex = index;
            _navVisible = true;
          }),
        ),
      ),
      ),
    );
  }
}

/// The Chats tab before signing in.
class _SignInToChat extends StatelessWidget {
  const _SignInToChat();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      appBar: AppBar(title: Text(tr('Chats')), centerTitle: false),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(AppIcons.messageCircle, size: 40, color: AppColors.textDisabled),
              const SizedBox(height: 12),
              Text(
                tr('Sign in to chat with your game groups and the places you book'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 20),
              SizedBox(height: 48, child: ElevatedButton(onPressed: () => context.push('/login'), child: Text(tr('Sign in')))),
            ],
          ),
        ),
      ),
    );
  }
}
