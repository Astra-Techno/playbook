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
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: Border.all(color: AppColors.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (var i = 0; i < items.length; i++)
            // Icons keep a 48px tap target; the chosen pill takes the rest and shortens its label if needed.
            i == currentIndex
                ? Flexible(
                    child: _Tab(item: items[i], selected: true, onTap: () => _tap(i)),
                  )
                : SizedBox(
                    width: 48,
                    child: _Tab(item: items[i], selected: false, onTap: () => _tap(i)),
                  ),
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
    // Re-measure the label once fonts finish loading (the web build fetches its
    // Tamil font after the first frame).
    return ListenableBuilder(
      listenable: PaintingBinding.instance.systemFonts,
      builder: (context, _) => Semantics(
        identifier: 'nav_${(item.id ?? item.label).toLowerCase()}',
        button: true,
        selected: selected,
        label: item.semanticLabel ?? item.label,
        child: ExcludeSemantics(
          child: GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: LayoutBuilder(
              builder: (context, box) {
                // On a narrow phone a long label would be cut off beside the icon; the
                // label already names the tab, so the chosen pill drops its icon instead.
                final showIcon = !selected || _fitLabelSize(context, item.label, box.maxWidth - 24 - 22 - 6) != null;
                return Center(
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
                        if (showIcon)
                          Icon(item.icon, size: 22, color: selected ? context.brand.onPrimary : AppColors.textMuted),
                        Flexible(
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            child: selected
                                ? ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 140),
                                    child: Padding(
                                      padding: EdgeInsets.only(left: showIcon ? 6 : 0),
                                      // Long (Tamil) labels shrink to fit on narrow phones instead of
                                      // being cut off; very long ones still end in an ellipsis.
                                      child: LayoutBuilder(
                                        builder: (context, box) => Text(
                                          item.label,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                          style: _labelStyle.copyWith(
                                            fontSize: _fitLabelSize(context, item.label, box.maxWidth) ?? _minLabelSize,
                                            color: context.brand.onPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

const _labelStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w800);
const _minLabelSize = 11.0;

/// Largest font size from 14px down to [_minLabelSize] at which [text] fits on one
/// line in [maxWidth], measured in the inherited (theme) font; null if none does.
double? _fitLabelSize(BuildContext context, String text, double maxWidth) {
  final base = DefaultTextStyle.of(context).style.merge(_labelStyle);
  if (!maxWidth.isFinite) return base.fontSize;
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  for (var size = base.fontSize ?? 14; size >= _minLabelSize; size -= 0.5) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: base.copyWith(fontSize: size),
      ),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    if (width <= maxWidth) return size;
  }
  return null;
}
