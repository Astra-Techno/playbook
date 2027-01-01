import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme.dart';

class AppNavItem {
  final IconData icon;
  final String label;

  /// What a screen reader says; defaults to [label].
  final String? semanticLabel;

  /// Stable test id ("nav_<id>") that does not change with the language; defaults to [label].
  final String? id;
  const AppNavItem({required this.icon, required this.label, this.semanticLabel, this.id});
}

/// Floating bottom bar for both apps. Every tab shows its icon with its name
/// under it, so nobody has to guess what an icon means; the chosen tab's icon
/// sits on a brand pill. Long (Tamil) names shrink to fit their tab.
class AppNavBar extends StatelessWidget {
  final List<AppNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  /// The chosen tab's icon on a brand pill (business app); off, the icon and name turn the brand colour.
  final bool pill;

  const AppNavBar({super.key, required this.items, required this.currentIndex, required this.onTap, this.pill = true});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final height = scale <= 1 ? 68.0 : 68 + (scale - 1) * 16;
    // Customer app: a round glass pill floating over the page, as in the big booking apps.
    final glass = !pill;
    final radius = glass ? height / 2 : 28.0;
    return Container(
      margin: EdgeInsets.fromLTRB(glass ? 16 : 12, 0, glass ? 16 : 12, bottom + 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: glass ? 0.12 : 0.08), blurRadius: 28, offset: const Offset(0, 10))],
      ),
      // Frosted: the page shows softly through it.
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: glass ? 22 : 16, sigmaY: glass ? 22 : 16),
          child: Container(
            height: height,
            padding: EdgeInsets.symmetric(horizontal: glass ? 6 : 4),
            decoration: BoxDecoration(
              color: glass ? const Color(0xFFF4F4F6).withValues(alpha: 0.78) : Colors.white.withValues(alpha: 0.86),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: glass ? Colors.white.withValues(alpha: 0.9) : AppColors.border, width: glass ? 1.2 : 1),
            ),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(child: _Tab(item: items[i], selected: i == currentIndex, pill: pill, onTap: () => _tap(i))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _tap(int index) {
    if (index == currentIndex) return;
    HapticFeedback.selectionClick();
    onTap(index);
  }
}

class _Tab extends StatelessWidget {
  final AppNavItem item;
  final bool selected;
  final VoidCallback onTap;
  final bool pill;

  const _Tab({required this.item, required this.selected, required this.onTap, required this.pill});

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    // Customer app: every icon and name in dark ink, the open one in navy and bold.
    final rest = pill ? AppColors.textSecondary : AppColors.textPrimary;
    final color = selected ? brand : rest;
    return Semantics(
      identifier: 'nav_${(item.id ?? item.label).toLowerCase()}',
      button: true,
      selected: selected,
      label: item.semanticLabel ?? item.label,
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          // Customer app: the chosen tab, icon and name, sits on a soft cream pill.
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 1),
            decoration: BoxDecoration(
              // The open tab: a rounder, deeper pill holding the icon and its name.
              color: selected && !pill ? const Color(0xFFD9D9E0) : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.full),
            ),
            child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: 52,
                height: 30,
                decoration: BoxDecoration(
                  color: selected && pill ? brand : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
                child: Icon(item.icon, size: 22, color: selected ? (pill ? context.brand.onPrimary : brand) : rest),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(fontSize: 12, fontWeight: selected ? FontWeight.w700 : FontWeight.w600, color: color, height: 1.2),
                  ),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }
}
