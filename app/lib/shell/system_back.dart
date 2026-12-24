import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../design/design.dart';

/// Makes the system's way back do what the back key on the screen does: the key and the gesture of Android, and the swipe
/// from the left edge on iOS ([EdgeSwipe]). The app has no pages below the open one, because it goes from address to
/// address.
///
/// A dialog or an open list closes first. Without [onBack] the system leaves the app: for a main screen.
class SystemBack extends StatelessWidget {
  const SystemBack({super.key, required this.onBack, required this.child});

  final VoidCallback? onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: onBack == null,
    onPopInvokedWithResult: (popped, _) {
      if (popped || OpenLists.closeLast()) return;
      onBack?.call();
    },
    child: child,
  );
}

/// Tells Android whether the app wants the next way back. Android asks before the key or the gesture, not after it.
///
/// Flutter's own answer is wrong when a dialog closes: the outer navigator speaks for itself alone, and forgets the
/// [SystemBack] of the page inside it. The system would then leave the app from any page.
bool tellSystemBack(GoRouter router, NavigationNotification told) {
  switch (WidgetsBinding.instance.lifecycleState) {
    case null || AppLifecycleState.detached:
      break;
    case _:
      unawaited(SystemNavigator.setFrameworkHandlesBack(told.canHandlePop || _pageWantsBack(router)));
  }
  return true;
}

bool _pageWantsBack(GoRouter router) {
  final last = router.routerDelegate.currentConfiguration.matches.lastOrNull;
  if (last is! ShellRouteMatch) return false;
  Route<Object?>? top;
  // It only looks: nothing is popped.
  last.navigatorKey.currentState?.popUntil((route) {
    top = route;
    return true;
  });
  return top?.popDisposition == RoutePopDisposition.doNotPop;
}

/// The swipe from the left edge of an iPhone or iPad. Flutter's own belongs to a page that slides over another one, and
/// here there is none. So nothing moves with the finger: the screen changes at its end.
///
/// It stands once around the whole app.
class EdgeSwipe extends StatefulWidget {
  const EdgeSwipe({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  State<EdgeSwipe> createState() => _EdgeSwipeState();
}

class _EdgeSwipeState extends State<EdgeSwipe> {
  /// As wide as the one of iOS.
  static const _edge = 20.0;

  /// As fast as a fling of Flutter's own swipe, in points a second, or this far.
  static const _fast = 300.0;
  static const _far = 100.0;

  double _moved = 0;
  late final _drag =
      HorizontalDragGestureRecognizer(debugOwner: this, supportedDevices: const {PointerDeviceKind.touch})
        ..onStart = ((_) => _moved = 0)
        ..onUpdate = ((update) => _moved += update.delta.dx)
        ..onEnd = _end;

  void _end(DragEndDetails end) {
    final speed = end.primaryVelocity ?? 0;
    if (speed < -_fast || (speed < _fast && _moved < _far)) return;
    unawaited(widget.router.routerDelegate.popRoute());
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Safari has a swipe of its own.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _edge + MediaQuery.paddingOf(context).left,
          child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: _drag.addPointer),
        ),
      ],
    );
  }
}
