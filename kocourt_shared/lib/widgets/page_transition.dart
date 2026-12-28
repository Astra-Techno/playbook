import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter/material.dart';
import '../core/theme.dart';

/// Sports-broadcast wipe: the new page sweeps in behind a slanted edge with
/// brand-coloured speed streaks, while the page underneath slides back.
Widget pushPageTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child, {
  /// While the back gesture drives the page, the wipe stays open: the gesture shrinks the page instead.
  bool backGesture = false,
}) {
  if (MediaQuery.disableAnimationsOf(context)) return child;

  final incoming = CurvedAnimation(
    parent: animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  final outgoing = CurvedAnimation(
    parent: secondaryAnimation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  final streak = context.brand.primary;

  return SlideTransition(
    position: Tween<Offset>(begin: Offset.zero, end: const Offset(-0.2, 0)).animate(outgoing),
    child: AnimatedBuilder(
      animation: incoming,
      child: child,
      // The widget tree stays the same at every value so the page keeps its state.
      builder: (context, page) => CustomPaint(
        foregroundPainter: _WipeStreakPainter(backGesture ? 1 : incoming.value, streak),
        child: ClipPath(
          clipper: _SlantClipper(backGesture ? 1 : incoming.value),
          clipBehavior: backGesture || incoming.value >= 1 ? Clip.none : Clip.antiAlias,
          child: page,
        ),
      ),
    ),
  );
}

/// Booking pass / confirmation: the page rises and settles like a ticket being handed over.
Widget ticketPageTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  if (MediaQuery.disableAnimationsOf(context)) return child;

  final rise = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
  final fade = CurvedAnimation(parent: animation, curve: const Interval(0, 0.6, curve: Curves.easeOut));

  return FadeTransition(
    opacity: fade,
    child: SlideTransition(
      position: Tween<Offset>(begin: const Offset(0, 0.16), end: Offset.zero).animate(rise),
      child: ScaleTransition(scale: Tween<double>(begin: 0.92, end: 1).animate(rise), child: child),
    ),
  );
}

/// Theme hook so plain `MaterialPageRoute` pushes get the same wipe; dialogs get the ticket rise.
class SportsPageTransitionsBuilder extends PageTransitionsBuilder {
  const SportsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (route.fullscreenDialog) return ticketPageTransition(context, animation, secondaryAnimation, child);
    if (defaultTargetPlatform != TargetPlatform.android) return pushPageTransition(context, animation, secondaryAnimation, child);
    return PredictiveBackPage(route: route, animation: animation, secondaryAnimation: secondaryAnimation, child: child);
  }
}

/// Android's predictive back: while the person swipes back from the edge, the page shrinks
/// and slides with the finger so the page underneath shows; letting go goes back, and
/// dragging back to the edge cancels. Taps and the back button keep the normal wipe.
class PredictiveBackPage extends StatefulWidget {
  const PredictiveBackPage({super.key, required this.route, required this.animation, required this.secondaryAnimation, required this.child});

  final PageRoute<dynamic> route;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<PredictiveBackPage> createState() => _PredictiveBackPageState();
}

class _PredictiveBackPageState extends State<PredictiveBackPage> with WidgetsBindingObserver {
  bool _dragging = false;
  bool _leaving = false;
  bool _fromLeft = true;

  bool get _enabled => widget.route.isCurrent && widget.route.popGestureEnabled;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_enabled) return false;
    widget.route.handleStartBackGesture(progress: 1 - backEvent.progress);
    setState(() {
      _dragging = true;
      _fromLeft = backEvent.swipeEdge == SwipeEdge.left;
    });
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    widget.route.handleUpdateBackGestureProgress(progress: 1 - backEvent.progress);
  }

  @override
  void handleCancelBackGesture() {
    widget.route.handleCancelBackGesture();
    setState(() => _dragging = false);
  }

  @override
  void handleCommitBackGesture() {
    widget.route.handleCommitBackGesture();
    setState(() {
      _dragging = false;
      _leaving = true;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gesture = _dragging || _leaving;
    // The same widgets at every moment, so the page keeps its state when a gesture starts or stops.
    return AnimatedBuilder(
      animation: widget.animation,
      child: pushPageTransition(context, widget.animation, widget.secondaryAnimation, widget.child, backGesture: gesture),
      builder: (context, page) {
        final t = gesture ? (1 - widget.animation.value).clamp(0.0, 1.0) : 0.0;
        final width = MediaQuery.sizeOf(context).width;
        return Opacity(
          opacity: _leaving ? widget.animation.value.clamp(0.0, 1.0) : 1,
          child: Transform.translate(
            offset: Offset((_fromLeft ? 1 : -1) * t * width * 0.06, 0),
            child: Transform.scale(
              scale: 1 - 0.1 * t,
              child: ClipRRect(borderRadius: BorderRadius.circular(32 * t), clipBehavior: t > 0 ? Clip.antiAlias : Clip.none, child: page),
            ),
          ),
        );
      },
    );
  }
}

/// Leading edge at the top for progress [t]; the bottom sits one slant further right.
double wipeEdgeX(double width, double t) => width - (width * 1.22) * t;

class _SlantClipper extends CustomClipper<Path> {
  const _SlantClipper(this.t);
  final double t;

  @override
  Path getClip(Size size) {
    final slant = size.width * 0.22;
    final top = wipeEdgeX(size.width, t);
    return Path()
      ..moveTo(top, 0)
      ..lineTo(size.width + slant, 0)
      ..lineTo(size.width + slant, size.height)
      ..lineTo(top + slant, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_SlantClipper oldClipper) => oldClipper.t != t;
}

class _WipeStreakPainter extends CustomPainter {
  const _WipeStreakPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final slant = size.width * 0.22;
    final top = wipeEdgeX(size.width, t);
    final strength = math.sin(math.pi * t);
    void streak(double gap, double width, double alpha) {
      final x = top - gap;
      canvas.drawPath(
        Path()
          ..moveTo(x - width, 0)
          ..lineTo(x, 0)
          ..lineTo(x + slant, size.height)
          ..lineTo(x - width + slant, size.height)
          ..close(),
        Paint()..color = color.withValues(alpha: alpha * strength),
      );
    }

    streak(0, 8, 1);
    streak(16, 3, 0.55);
  }

  @override
  bool shouldRepaint(_WipeStreakPainter oldDelegate) => oldDelegate.t != t || oldDelegate.color != color;
}
