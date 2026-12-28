import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../home/section_art.dart';
import '../../core/lang.dart';

/// Set once the intro has been seen, so it shows on first launch only.
final onboardingSeenKey = 'onboarding_seen';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _page = 0;

  static List<Map<String, String>> get _pages => [
    {'title': tr('Book anything near you'), 'desc': tr('Courts, halls, salons, repairs, home services, classes and more, sorted by how close they are.')},
    {'title': tr('Free times at a glance'), 'desc': tr('Pick a time or a date, pay safely, and your booking is confirmed.')},
    {'title': tr('Everything in one place'), 'desc': tr('Your bookings, payments and chats with each business, all in one app.')},
  ];

  /// Each slide previews the real thing it describes, in the app's own drawings.
  Widget _visual(int i) {
    switch (i) {
      case 0:
        const keys = ['sports', 'venues', 'beauty', 'home', 'repairs', 'vehicles', 'health', 'learning', 'pets'];
        return SizedBox(
          width: 252,
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [for (final k in keys) SectionArt(sectionKey: k, fallbackIcon: AppIcons.layoutGrid)],
          ),
        );
      case 1:
        return KoCard(
          kicker: tr('Free today'),
          title: 'Glow Salon',
          meta: tr('Haircut · 1.2 km'),
          badge: '4:30 PM',
          middle: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (t, state) in [('3:00', 0), ('3:30', 2), ('4:00', 0), ('4:30', 1), ('5:00', 0), ('5:30', 2)])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: state == 1 ? AppColors.playerPrimary : (state == 2 ? AppColors.borderLight : Colors.white),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: state == 1 ? AppColors.playerPrimary : AppColors.playerBorder),
                  ),
                  child: Text(
                    t,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: state == 1 ? Colors.white : (state == 2 ? AppColors.textDisabled : AppColors.playerInk),
                      decoration: state == 2 ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
            ],
          ),
        );
      default:
        return KoCard(
          kicker: tr('Coming up'),
          title: tr('Your bookings'),
          middle: Column(
            children: [
              _row('venues', 'Lakshmi Mahal', tr('Wedding · Sun 14 Feb')),
              _row('home', tr('AC service at home'), tr('Sat · 10 AM')),
              _row('sports', 'Smash Arena', tr('Badminton · Tue 7 PM')),
            ],
          ),
        );
    }
  }

  static Widget _row(String key, String title, String meta) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            SizedBox(width: 40, child: SectionArt(sectionKey: key, fallbackIcon: AppIcons.layoutGrid, radius: 11, padding: 4)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.playerInk)),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                ],
              ),
            ),
            Icon(AppIcons.checkCircle, size: 18, color: AppColors.secondary),
          ],
        ),
      );

  void _next() {
    if (_page < _pages.length - 1) {
      _pageCtrl.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    } else {
      _finish(signIn: true);
    }
  }

  /// Leaves onboarding through the router. Skip lands on Explore as a guest;
  /// Get started opens login above Explore, so Back returns there. (Pushing
  /// LoginScreen outside the router left a new user on a phone form with no
  /// way back: Back closed the app.)
  Future<void> _finish({required bool signIn}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(onboardingSeenKey, true);
    if (!mounted) return;
    context.go('/');
    if (signIn) context.push('/login');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.playerSurface,
      body: SafeArea(
        child: Column(
          children: [
            // Skip
            Align(
              alignment: Alignment.topRight,
              child: TextButton(
                onPressed: () => _finish(signIn: false),
                child: Text(tr('Skip'), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
              ),
            ),
            // Pages
            Expanded(
              child: PageView.builder(
                controller: _pageCtrl,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) {
                  final p = _pages[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 40),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _visual(i),
                        const SizedBox(height: 40),
                        Text(p['title'] as String, style: AppFonts.display(fontSize: 26, height: 1.15), textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Text(p['desc'] as String, style: TextStyle(fontSize: 15, color: AppColors.textSecondary, height: 1.5), textAlign: TextAlign.center),
                      ],
                    ),
                  );
                },
              ),
            ),
            // Dots
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_pages.length, (i) => AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: _page == i ? 24 : 8,
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: _page == i ? AppColors.playerPrimary : AppColors.textDisabled,
                  borderRadius: BorderRadius.circular(4),
                ),
              )),
            ),
            const SizedBox(height: 32),
            // Button
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: SizedBox(
                width: double.infinity, height: 52,
                child: ElevatedButton(
                  onPressed: _next,
                  child: Text(_page == _pages.length - 1 ? tr('Get started') : tr('Next'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                ),
              ),
            ),
            SizedBox(height: MediaQuery.of(context).padding.bottom + 24),
          ],
        ),
      ),
    );
  }
}
