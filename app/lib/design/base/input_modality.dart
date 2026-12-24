import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// How the person last acted, for the whole app.
///
/// * [keyboard] is what `:focus-visible` is in a browser: the ring shows on a focused control after a key press, never
///   after a pointer.
/// * [isSecondClick] is the second click of a double click. A row changes under the pointer when it is pressed (Discard
///   gives way to Undo), so such a click is never taken for a press of what has just appeared.
///
/// It listens while at least one control is on screen.
class InputModality {
  InputModality._();

  static final instance = InputModality._();

  static const _doubleClick = Duration(milliseconds: 500);
  static const double _sameSpot = 8;

  /// A touch screen starts without a ring. A browser and a computer show it on a control that is focused from the start.
  final ValueNotifier<bool> keyboard = ValueNotifier(true);

  int _users = 0;
  Offset? _lastPress;
  Timer? _lastPressEnds;

  static bool get _touchFirst =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

  void attach() {
    if (_users++ > 0) return;
    keyboard.value = !_touchFirst;
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  void detach() {
    if (--_users > 0) return;
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _lastPressEnds?.cancel();
    _lastPress = null;
  }

  static final _modifiers = {
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
  };

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && !_modifiers.contains(event.logicalKey)) keyboard.value = true;
    return false;
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) keyboard.value = false;
  }

  /// Says that a control was pressed at [position] and answers whether this was the second click of a double click.
  bool isSecondClick(Offset position) {
    final last = _lastPress;
    final second = last != null && (last - position).distance < _sameSpot;
    _lastPress = position;
    _lastPressEnds?.cancel();
    _lastPressEnds = Timer(_doubleClick, () => _lastPress = null);
    return second;
  }
}
