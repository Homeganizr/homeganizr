import 'package:flutter/widgets.dart';

/// One CSS transition: when [to] changes, the value runs from where it is to the new one.
///
/// A transition that turns back before its end takes as much time as it has moved, as in a browser. So a quick press
/// goes down and comes up again at the same speed.
class CssTransition<T> {
  CssTransition({
    required TickerProvider vsync,
    required T value,
    required this.lerp,
    required VoidCallback onTick,
    this.same = _equal,
  }) : _from = value,
       _to = value,
       _origin = value,
       _controller = AnimationController(vsync: vsync, value: 1)..addListener(onTick);

  final T Function(T from, T to, double t) lerp;
  final bool Function(T a, T b) same;
  final AnimationController _controller;
  T _from;
  T _to;

  /// Where the running transition would go if it turned back.
  T _origin;
  Curve _curve = Curves.linear;

  /// How much of the full way the running transition covers: less than 1 after a turn back.
  double _share = 1;

  double get _progress => _curve.transform(_controller.value);

  T get value => _controller.value >= 1 ? _to : lerp(_from, _to, _progress);

  void to(T next, {required Duration duration, required Curve curve}) {
    if (same(next, _to)) return;
    final from = value;
    final turnsBack = _controller.isAnimating && same(next, _origin);
    _share = turnsBack ? _progress * _share + (1 - _share) : 1;
    _origin = turnsBack ? _to : from;
    _from = from;
    _to = next;
    _curve = curve;
    _controller.stop();
    if (duration == Duration.zero) {
      _controller.value = 1;
    } else {
      _controller
        ..duration = duration * _share
        ..value = 0
        ..forward();
    }
  }

  static bool _equal(Object? a, Object? b) => a == b;

  void dispose() => _controller.dispose();
}
