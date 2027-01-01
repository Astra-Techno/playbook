import 'package:flutter/material.dart';
import '../core/theme.dart';

/// The loading look for a screen or a section: grey shapes where the content will be,
/// with a soft shine passing over them, instead of a spinner. The page feels ready
/// sooner and nothing jumps when the content arrives.
///
/// [AppLoader] is a list of cards; [AppLoader.page] is a detail page (a picture, a title,
/// lines of text). With the phone's Reduce motion setting on, the shapes stay still.
class AppLoader extends StatelessWidget {
  const AppLoader({super.key}) : page = false;
  const AppLoader.page({super.key}) : page = true;

  final bool page;

  @override
  Widget build(BuildContext context) {
    final content = page ? const _PageSkeleton() : const _ListSkeleton();
    return Semantics(
      label: 'Loading',
      liveRegion: true,
      child: ExcludeSemantics(
        child: AppShimmer(
          child: LayoutBuilder(builder: (context, box) {
            // In a sized area the shapes fill it and are cut at the bottom; in a list they take their own height.
            if (!box.hasBoundedHeight) return content;
            return ClipRect(
              child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: content),
            );
          }),
        ),
      ),
    );
  }
}

/// A grey block standing in for content that is loading. Put it inside [AppShimmer].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 12, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: ShapeDecoration(
          color: const Color(0xFFE5E7EB),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
        ),
      );
}

/// Passes a soft shine across its [child] from left to right, over and over.
class AppShimmer extends StatefulWidget {
  const AppShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<AppShimmer> createState() => _AppShimmerState();
}

class _AppShimmerState extends State<AppShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _shine.stop();
    } else if (!_shine.isAnimating) {
      _shine.repeat();
    }
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _shine,
      child: widget.child,
      builder: (context, child) {
        final x = _shine.value * 3 - 1; // the shine travels from off the left edge to off the right
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment(x - 1, -0.3),
            end: Alignment(x + 1, 0.3),
            colors: const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)],
            stops: const [0.3, 0.5, 0.7],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}

class _ListSkeleton extends StatelessWidget {
  const _ListSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: ShapeDecoration(
                color: Colors.white,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  side: const BorderSide(color: AppColors.borderLight),
                ),
              ),
              child: Row(
                children: [
                  const SkeletonBox(width: 52, height: 52, radius: 14),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(widthFactor: i.isEven ? 0.7 : 0.55, child: const SkeletonBox(height: 14)),
                        const SizedBox(height: 10),
                        FractionallySizedBox(widthFactor: i.isEven ? 0.45 : 0.6, child: const SkeletonBox(height: 10)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PageSkeleton extends StatelessWidget {
  const _PageSkeleton();

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBox(height: 220 + top, radius: 0),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              FractionallySizedBox(widthFactor: 0.7, child: SkeletonBox(height: 22)),
              SizedBox(height: 12),
              FractionallySizedBox(widthFactor: 0.45, child: SkeletonBox(height: 12)),
              SizedBox(height: 24),
              Row(children: [
                Expanded(child: SkeletonBox(height: 64, radius: 14)),
                SizedBox(width: 10),
                Expanded(child: SkeletonBox(height: 64, radius: 14)),
                SizedBox(width: 10),
                Expanded(child: SkeletonBox(height: 64, radius: 14)),
              ]),
              SizedBox(height: 24),
              SkeletonBox(height: 12),
              SizedBox(height: 10),
              SkeletonBox(height: 12),
              SizedBox(height: 10),
              FractionallySizedBox(widthFactor: 0.6, child: SkeletonBox(height: 12)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Brand-colour ring with rounded ends on a pale track, for buttons and fields.
/// Pass [color] white on a filled button.
class AppSpinner extends StatelessWidget {
  final double size;
  final double strokeWidth;
  final Color? color;
  const AppSpinner({super.key, this.size = 20, this.strokeWidth = 2.4, this.color});

  @override
  Widget build(BuildContext context) {
    final ring = color ?? context.brand.primary;
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        color: ring,
        backgroundColor: ring.withValues(alpha: 0.15),
        strokeWidth: strokeWidth,
        strokeCap: StrokeCap.round,
      ),
    );
  }
}
