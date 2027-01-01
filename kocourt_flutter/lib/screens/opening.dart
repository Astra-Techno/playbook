// The opening (step 6 Opening board): carries on from the navy start screen with the K.
// The amber ball drops in and the name fades up, then it fades away over Home. Under a
// second, shown once per start, and it never holds the app back: Home loads underneath.
// When the phone asks for less motion it only fades.
import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

class Opening extends StatefulWidget {
  const Opening({super.key, required this.child});

  final Widget child;

  /// Shown once per start of the app, not when the tree is rebuilt.
  static bool shown = false;

  @override
  State<Opening> createState() => _OpeningState();
}

class _OpeningState extends State<Opening> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _done = Opening.shown;

  @override
  void initState() {
    super.initState();
    if (_done) return;
    Opening.shown = true;
    _c.forward().whenComplete(() {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Stack(children: [
      widget.child,
      AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          // 0–0.65: the ball and the name; 0.65–1: everything fades over Home.
          final out = still ? 1.0 - Curves.easeOut.transform(((t - 0.5) / 0.5).clamp(0.0, 1.0)) : 1.0 - Curves.easeOut.transform(((t - 0.65) / 0.35).clamp(0.0, 1.0));
          final ball = still ? 1.0 : Curves.easeOutBack.transform((t / 0.35).clamp(0.0, 1.0));
          final name = still ? 1.0 : Curves.easeOut.transform(((t - 0.2) / 0.3).clamp(0.0, 1.0));
          return IgnorePointer(
            ignoring: t > 0.65,
            child: Opacity(
              opacity: out,
              child: ColoredBox(
                color: AppColors.primary,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(width: 160, height: 160, child: CustomPaint(painter: KoMark(ball: ball))),
                    const SizedBox(height: 18),
                    Opacity(
                      opacity: name,
                      child: Transform.translate(
                        offset: Offset(0, 12 * (1 - name)),
                        child: const Text.rich(
                          TextSpan(children: [
                            TextSpan(text: 'Reserv', style: TextStyle(color: Colors.white)),
                            TextSpan(text: 'd', style: TextStyle(color: AppColors.amber)),
                          ]),
                          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 0.2, decoration: TextDecoration.none),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    ]);
  }
}

/// The K with its amber ball, drawn the same as the app icon. [ball] from 0 (above, unseen) to 1 (in place).
class KoMark extends CustomPainter {
  const KoMark({this.ball = 1});

  final double ball;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height * 0.84;
    final cx = size.width * 0.47, cy = size.height / 2;
    final w = h * 0.19;
    final top = cy - h / 2, bot = cy + h / 2;
    final x0 = cx - h * 0.30;
    final p = Paint()
      ..color = Colors.white
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x0, top + w / 2), Offset(x0, bot - w / 2), p);
    canvas.drawLine(Offset(x0 + w * 0.15, cy + h * 0.04), Offset(cx + h * 0.24, top + w / 2), p);
    canvas.drawLine(Offset(x0 + h * 0.16, cy - h * 0.06), Offset(cx + h * 0.30, bot - w / 2), p);
    if (ball <= 0) return;
    final r = h * 0.12;
    final by = top + h * 0.06;
    canvas.drawCircle(Offset(cx + h * 0.50, by - (1 - ball) * h * 0.5), r, Paint()..color = AppColors.amber.withValues(alpha: ball.clamp(0.0, 1.0)));
  }

  @override
  bool shouldRepaint(KoMark old) => old.ball != ball;
}
