
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter/material.dart';

/// Forward and back (step 6 Opening board): the new page slides in from the right over the one
/// underneath, which drifts left and dims a little. When the phone asks for less motion, it fades.
Widget pushPageTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child, {
  /// While the back gesture drives the page, it stays in place: the gesture shrinks the page instead.
  bool backGesture = false,
}) {
  if (MediaQuery.disableAnimationsOf(context)) return FadeTransition(opacity: animation, child: child);

  final incoming = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  final outgoing = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);

  return SlideTransition(
    position: Tween<Offset>(begin: Offset.zero, end: const Offset(-0.25, 0)).animate(outgoing),
    child: backGesture
        ? child
        : SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(incoming),
            child: DecoratedBox(
              // A soft edge so the page reads as lying on top while it slides.
              decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x2216284C), blurRadius: 24, offset: Offset(-6, 0))]),
              child: child,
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
  if (MediaQuery.disableAnimationsOf(context)) return FadeTransition(opacity: animation, child: child);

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

/// Theme hook so plain `MaterialPageRoute` pushes get the same slide; dialogs get the ticket rise.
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
/// dragging back to the edge cancels. Taps and the back button keep the normal slide.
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
