import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme.dart';

class AppNavItem {
  final IconData icon;
  final String label;

  /// What a screen reader says; defaults to [label].
  final String? semanticLabel;
  const AppNavItem({required this.icon, required this.label, this.semanticLabel});
}

/// Floating bottom bar for both apps. The chosen tab grows into a brand pill with its
/// label; the others show only their icon, so long (Tamil) labels still fit.
class AppNavBar extends StatelessWidget {
  final List<AppNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const AppNavBar({super.key, required this.items, required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final height = scale <= 1 ? 64.0 : 64 + (scale - 1) * 20;
    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, bottom + 10),
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 4)),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var i = 0; i < items.length; i++)
            // Icons keep a 44px tap target; the chosen pill takes the rest and shortens its label if needed.
            i == currentIndex
                ? Flexible(child: _Tab(item: items[i], selected: true, onTap: () => _tap(i)))
                : SizedBox(width: 44, child: _Tab(item: items[i], selected: false, onTap: () => _tap(i))),
        ],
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

  const _Tab({required this.item, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    return Semantics(
      identifier: 'nav_${item.label.toLowerCase()}',
      button: true,
      selected: selected,
      label: item.semanticLabel ?? item.label,
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              height: 44,
              padding: EdgeInsets.symmetric(horizontal: selected ? 12 : 0),
              decoration: BoxDecoration(
                color: selected ? brand : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.full),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(item.icon, size: 22, color: selected ? context.brand.onPrimary : AppColors.textMuted),
                  Flexible(
                    child: AnimatedSize(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: selected
                        ? ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: context.brand.onPrimary),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
