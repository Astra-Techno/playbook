import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../home/widgets/day_strip.dart';

/// Set once the intro has been seen, so it shows on first launch only.
const onboardingSeenKey = 'onboarding_seen';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _page = 0;

  static const _pages = [
    {'title': 'Find courts near you', 'desc': 'Football, badminton, cricket, tennis and more, sorted by how close they are.'},
    {'title': 'See free hours at a glance', 'desc': 'Every venue shows its day. Pick an hour, pay, and your pass is ready.'},
    {'title': 'Play with your crew', 'desc': 'Add your squad, fill open spots from Play, and rebook in one tap.'},
  ];

  /// Each slide previews the real feature it describes.
  Widget _visual(int i) {
    switch (i) {
      case 0:
        const sports = ['turf', 'shuttle', 'cricket', 'tennis', 'swimming', 'basket'];
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            for (final sp in sports)
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [sportTint(sp).bg, Colors.white]),
                  border: Border.all(color: AppColors.border),
                ),
                child: SportIcon(sp, size: 36, tint: Colors.white),
              ),
          ],
        );
      case 1:
        return KoCard(
          sport: 'turf',
          kicker: tr('Free tonight'),
          title: 'Kick Arena',
          meta: '${tr('Football')} · ${tr('{0} km', [2.4])}',
          badge: '7 PM',
          middle: const DayStrip(strip: 'ttfftftttftftfppt', tone: Color(0xFF047857), highlightHour: 19),
        );
      default:
        return KoCard(
          kicker: tr('Your squad'),
          title: 'Tuesday 5s',
          meta: 'Kick Arena · Tue 7 PM',
          badge: '\u20B9240',
          middle: JerseyRow(names: const ['Arjun K', 'Ravi', 'Sam', 'Priya'], open: 1, note: tr('{0} open', [1])),
        );
    }
  }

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
      backgroundColor: AppColors.surface,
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
                        if (i == 0) ...[const PlayerLanguageSwitch(), const SizedBox(height: 28)],
                        _visual(i),
                        const SizedBox(height: 40),
                        Text(tr(p['title']!), style: AppFonts.display(fontSize: 26, height: 1.15), textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Text(tr(p['desc']!), style: TextStyle(fontSize: 15, color: AppColors.textSecondary, height: 1.5), textAlign: TextAlign.center),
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
                  color: _page == i ? AppColors.primary : AppColors.textDisabled,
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
