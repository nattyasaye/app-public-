import 'package:flutter/material.dart';

/// Lightweight horizontal swipe pager for Month, Week, and Day Calendar views.
///
/// Uses Flutter's built-in [GestureDetector] horizontal drag arena so vertical
/// scrolling inside child [ListView] / [SingleChildScrollView] widgets and
/// taps on nested controls continue winning their respective gestures without
/// conflict. Period changes animate subtly along the horizontal axis unless
/// `MediaQuery.disableAnimationsOf(context)` is enabled or the active
/// [transitionScope] changes (e.g., switching view modes or calendar systems).
class CalendarSwipePager extends StatefulWidget {
  static const double minSwipeVelocityPxPerSec = 220.0;
  static const double minSwipeDistancePx = 48.0;
  static const Duration transitionDuration = Duration(milliseconds: 200);

  /// Identifies the active mode/system pair so switching between Month/Week/Day
  /// or Gregorian/Ethiopian does not trigger a horizontal period slide.
  final String transitionScope;

  /// Identifies the currently visible period (e.g., month, week, or day).
  final String periodKey;

  /// Monotonic integer order for [periodKey] within [transitionScope], used to
  /// determine slide direction consistently across swipes, buttons, jumps, and
  /// Back navigation.
  final int periodOrder;

  /// Invoked with `+1` on swipe left (next period) and `-1` on swipe right
  /// (previous period).
  final ValueChanged<int> onStepPeriod;

  /// Active period content (typically a vertically scrollable [ListView]).
  final Widget child;

  const CalendarSwipePager({
    super.key,
    required this.transitionScope,
    required this.periodKey,
    required this.periodOrder,
    required this.onStepPeriod,
    required this.child,
  });

  @override
  State<CalendarSwipePager> createState() => _CalendarSwipePagerState();
}

class _CalendarSwipePagerState extends State<CalendarSwipePager> {
  double _accumulatedDragDx = 0.0;
  int _transitionDirection = 0;

  @override
  void didUpdateWidget(covariant CalendarSwipePager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transitionScope != widget.transitionScope) {
      _transitionDirection = 0;
      _accumulatedDragDx = 0.0;
      return;
    }
    if (oldWidget.periodKey != widget.periodKey) {
      if (widget.periodOrder > oldWidget.periodOrder) {
        _transitionDirection = 1;
      } else if (widget.periodOrder < oldWidget.periodOrder) {
        _transitionDirection = -1;
      } else {
        _transitionDirection = 0;
      }
      _accumulatedDragDx = 0.0;
    }
  }

  void _handleHorizontalDragStart(DragStartDetails _) {
    _accumulatedDragDx = 0.0;
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    _accumulatedDragDx += details.primaryDelta ?? details.delta.dx;
  }

  void _handleHorizontalDragCancel() {
    _accumulatedDragDx = 0.0;
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    final dragDx = _accumulatedDragDx;
    _accumulatedDragDx = 0.0;

    int delta = 0;
    if (velocity <= -CalendarSwipePager.minSwipeVelocityPxPerSec) {
      delta = 1;
    } else if (velocity >= CalendarSwipePager.minSwipeVelocityPxPerSec) {
      delta = -1;
    } else if (dragDx <= -CalendarSwipePager.minSwipeDistancePx) {
      delta = 1;
    } else if (dragDx >= CalendarSwipePager.minSwipeDistancePx) {
      delta = -1;
    }

    if (delta != 0) {
      _transitionDirection = delta;
      widget.onStepPeriod(delta);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final keyedChild = KeyedSubtree(
      key: ValueKey<String>(widget.periodKey),
      child: widget.child,
    );

    final Widget body;
    if (disableAnimations) {
      body = keyedChild;
    } else {
      body = ClipRect(
        child: AnimatedSwitcher(
          duration: CalendarSwipePager.transitionDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (Widget? currentChild, List<Widget> previousChildren) {
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            );
          },
          transitionBuilder: (Widget child, Animation<double> animation) {
            if (_transitionDirection == 0) {
              return FadeTransition(opacity: animation, child: child);
            }
            final isIncoming = child.key == ValueKey<String>(widget.periodKey);
            final direction = _transitionDirection.toDouble();
            // Incoming period slides in from right (+0.08) when stepping forward
            // or from left (-0.08) when stepping backward. Outgoing exits opposite.
            final beginOffset = Offset(
              isIncoming ? direction * 0.08 : -direction * 0.08,
              0.0,
            );
            final offsetAnimation = Tween<Offset>(
              begin: beginOffset,
              end: Offset.zero,
            ).animate(animation);
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: offsetAnimation,
                child: child,
              ),
            );
          },
          child: keyedChild,
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _handleHorizontalDragStart,
      onHorizontalDragUpdate: _handleHorizontalDragUpdate,
      onHorizontalDragEnd: _handleHorizontalDragEnd,
      onHorizontalDragCancel: _handleHorizontalDragCancel,
      child: body,
    );
  }
}
