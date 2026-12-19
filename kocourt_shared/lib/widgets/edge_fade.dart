import 'package:flutter/material.dart';

/// Fades the right edge of a horizontal row (chips that scroll), so a chip
/// cut at the screen edge reads as "more this way" rather than a broken label.
class EdgeFade extends StatelessWidget {
  const EdgeFade({super.key, required this.child, this.width = 28});

  final Widget child;

  /// How wide the fade is, in logical pixels.
  final double width;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) {
        final stop = rect.width <= 0 ? 1.0 : (1 - width / rect.width).clamp(0.0, 1.0);
        return LinearGradient(
          colors: const [Colors.black, Colors.black, Colors.transparent],
          stops: [0, stop, 1],
        ).createShader(rect);
      },
      child: child,
    );
  }
}
