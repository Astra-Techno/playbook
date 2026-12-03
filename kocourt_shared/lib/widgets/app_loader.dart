import 'package:flutter/material.dart';
import '../core/theme.dart';

/// The one loading look for a screen or a section: a centred brand-colour ring.
class AppLoader extends StatelessWidget {
  const AppLoader({super.key});

  @override
  Widget build(BuildContext context) => const Center(child: AppSpinner(size: 32, strokeWidth: 3.2));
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
