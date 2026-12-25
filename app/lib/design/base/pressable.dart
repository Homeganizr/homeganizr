import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'input_modality.dart';
import 'mouse_scroll.dart';
import 'page_text.dart';
import 'web_press.dart';

/// Forces the look of a state. Only the component sheet uses it, to show the states side by side.
enum PreviewState { hover, pressed, focus }

/// What a control shows now.
@immutable
class PressState {
  const PressState({this.hovered = false, this.pressed = false, this.focused = false});

  final bool hovered;
  final bool pressed;

  /// Focused by the keyboard: the ring shows.
  final bool focused;
}

/// Which keys press the control, as in a browser.
enum PressKeys {
  /// Enter at once, Space on release.
  button,

  /// Enter only.
  link,

  /// Space only, on release: a checkbox, a switch, a radio. Enter is left to the form.
  toggle,
}

/// The behaviour of everything that can be pressed. It draws nothing: [builder] does.
///
/// * The press shows on pointer down, before any gesture is recognised, and ends when the pointer leaves or a scroll
///   starts. A touch shows for 150 ms at least, as in Chromium, so that a quick tap can be seen.
/// * Space and Enter show it too.
/// * A [busy] control keeps focus, says that it is disabled and does nothing.
/// * Without [onPressed] the control is disabled: no focus, no press.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onPressed,
    required this.builder,
    required this.semantics,
    this.busy = false,
    this.keys = PressKeys.button,
    this.focusNode,
    this.autofocus = false,
    this.skipTraversal = false,
    this.preview,
    this.ignoreSecondClick = false,
    this.onKey,
    this.onFocusChange,
    this.selectable = false,
    this.keepsFocus = false,
    this.cursor,
  });

  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, PressState state) builder;

  /// What a screen reader gets. Give [onTap] to the properties as it comes. The child adds nothing to it.
  final SemanticsProperties Function(VoidCallback? onTap) semantics;

  final bool busy;
  final PressKeys keys;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Out of the Tab order, but still able to take focus (the other keys of a radio group).
  final bool skipTraversal;
  final PreviewState? preview;

  /// For a control that takes the place of another one under the pointer. See [InputModality.isSecondClick].
  final bool ignoreSecondClick;

  /// Sees each key first, for the arrow keys of a group.
  final KeyEventResult Function(KeyEvent event)? onKey;
  final ValueChanged<bool>? onFocusChange;

  /// The text inside can be selected with the text around it. Only for links.
  final bool selectable;

  /// A pointer leaves the focus where it is: for a sign inside the field that has it. The Tab key still stops here.
  final bool keepsFocus;
  final MouseCursor? cursor;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  static const _shortestTouch = Duration(milliseconds: 150);

  /// A screen reader's press, or the browser's click on a link after Enter, can follow a press that already counted.
  static const _echo = Duration(milliseconds: 400);

  FocusNode? _ownNode;
  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode());

  FocusNode? _page;
  bool _hovered = false;
  bool _focused = false;
  int? _pointer;
  bool _pointerInside = false;
  bool _keyHeld = false;
  Timer? _touchLinger;
  Timer? _echoEnds;

  bool get _active => widget.onPressed != null && !widget.busy;
  bool get _pressed => (_pointer != null && _pointerInside) || _keyHeld || (_touchLinger?.isActive ?? false);

  @override
  void initState() {
    super.initState();
    preparePresses();
    InputModality.instance.attach();
    if (widget.keepsFocus) browserFocusKeepers.add(widget.semantics(null).identifier!);
    InputModality.instance.keyboard.addListener(_onModality);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page = PageFocus.of(context);
  }

  @override
  void didUpdateWidget(Pressable old) {
    super.didUpdateWidget(old);
    if (!_active) _release();
    if (widget.onPressed == null && _node.hasPrimaryFocus) _page?.requestFocus();
  }

  @override
  void deactivate() {
    if (_node.hasPrimaryFocus) {
      final page = _page;
      // It may only move to another place in the tree. Then it keeps the focus.
      scheduleMicrotask(() {
        if (!mounted && (page?.context?.mounted ?? false)) page!.requestFocus();
      });
    }
    super.deactivate();
  }

  @override
  void dispose() {
    if (widget.keepsFocus) browserFocusKeepers.remove(widget.semantics(null).identifier);
    InputModality.instance.keyboard.removeListener(_onModality);
    InputModality.instance.detach();
    _touchLinger?.cancel();
    _echoEnds?.cancel();
    _ownNode?.dispose();
    super.dispose();
  }

  void _onModality() {
    if (_focused) setState(() {});
  }

  void _release() {
    _pointer = null;
    _keyHeld = false;
    _touchLinger?.cancel();
    _touchLinger = null;
  }

  void _press({Offset? at}) {
    if (!_active) return;
    if (at != null && InputModality.instance.isSecondClick(at) && widget.ignoreSecondClick) return;
    _echoEnds?.cancel();
    _echoEnds = Timer(_echo, () {});
    widget.onPressed!();
  }

  void _semanticPress() {
    if (_echoEnds?.isActive ?? false) return;
    if (_active) widget.onPressed!();
  }

  bool _isInside(Offset global) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize && (Offset.zero & box.size).contains(box.globalToLocal(global));
  }

  void _onDown(PointerDownEvent event) {
    if (!_active || _pointer != null) return;
    if (event.kind == PointerDeviceKind.mouse) {
      if (event.buttons != kPrimaryButton) return;
      if (!widget.keepsFocus) _node.requestFocus();
    }
    setState(() {
      _pointer = event.pointer;
      _pointerInside = true;
      _touchLinger?.cancel();
      _touchLinger = event.kind == PointerDeviceKind.touch
          ? Timer(_shortestTouch, () {
              if (mounted) setState(() {});
            })
          : null;
    });
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final inside = _isInside(event.position);
    if (inside != _pointerInside) {
      setState(() {
        _pointerInside = inside;
        if (!inside) _touchLinger?.cancel();
      });
    }
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer == _pointer) setState(() => _pointer = null);
  }

  /// Something else took the pointer: a scroll, or the system.
  void _onCancel() {
    if (_pointer == null && _touchLinger == null) return;
    setState(() {
      _pointer = null;
      _touchLinger?.cancel();
    });
  }

  void _onTapUp(TapUpDetails details) {
    if (!_active || !_isInside(details.globalPosition) || MouseScroll.draggedIn(context)) return;
    if (details.kind == PointerDeviceKind.touch && !widget.keepsFocus) _node.requestFocus();
    if (widget.keys == PressKeys.link && _opensNewTab) return;
    _press(at: details.globalPosition);
  }

  /// The browser opens a link in a new tab for this click.
  bool get _opensNewTab {
    final keyboard = HardwareKeyboard.instance;
    return kIsWeb && (keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isShiftPressed);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final own = widget.onKey?.call(event);
    if (own != null && own != KeyEventResult.ignored) return own;
    final key = event.logicalKey;
    final isEnter = key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
    final isSpace = key == LogicalKeyboardKey.space;
    final counts = switch (widget.keys) {
      PressKeys.button => isEnter || isSpace,
      PressKeys.link => isEnter,
      PressKeys.toggle => isSpace,
    };
    if (!counts) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      final keyboard = HardwareKeyboard.instance;
      if (keyboard.isControlPressed || keyboard.isMetaPressed || keyboard.isAltPressed) return KeyEventResult.ignored;
      if (_active) {
        setState(() => _keyHeld = true);
        if (isEnter) _press();
      }
    } else if (event is KeyUpEvent && _keyHeld) {
      setState(() => _keyHeld = false);
      if (isSpace) _press();
    }
    return KeyEventResult.handled;
  }

  void _onFocus(bool focused) {
    setState(() {
      _focused = focused;
      if (!focused) _keyHeld = false;
    });
    if (focused && widget.busy) {
      final name = widget.semantics(null).identifier;
      if (name != null) WidgetsBinding.instance.addPostFrameCallback((_) => focusInBrowser(name));
    }
    widget.onFocusChange?.call(focused);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final preview = widget.preview;
    final state = PressState(
      hovered: preview == PreviewState.hover || (_active && _hovered),
      pressed: preview == PreviewState.pressed || (_active && _pressed),
      focused: preview == PreviewState.focus || (_focused && InputModality.instance.keyboard.value),
    );
    Widget child = ExcludeSemantics(child: widget.builder(context, state));
    if (!widget.selectable) child = SelectionContainer.disabled(child: child);
    return Semantics.fromProperties(
      container: true,
      properties: widget.semantics(_active ? _semanticPress : null),
      child: Focus(
        focusNode: _node,
        autofocus: widget.autofocus,
        canRequestFocus: enabled,
        skipTraversal: widget.skipTraversal || preview != null,
        onKeyEvent: _onKey,
        onFocusChange: _onFocus,
        child: MouseRegion(
          cursor: _active ? (widget.cursor ?? SystemMouseCursors.click) : SystemMouseCursors.forbidden,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Listener(
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: (_) => _onCancel(),
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              gestures: {
                _PressRecognizer: GestureRecognizerFactoryWithHandlers<_PressRecognizer>(
                  // No limit to how far the pointer moves inside the control, as in a browser. A scroll still wins.
                  () => _PressRecognizer(debugOwner: this, preAcceptSlopTolerance: null, postAcceptSlopTolerance: null),
                  (recognizer) => recognizer
                    ..onTapUp = _onTapUp
                    ..onTapCancel = _onCancel,
                ),
              },
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A tap that a mouse wins as soon as its button goes down, and a finger when it has rested on the control for a while.
/// Otherwise the selection of the page's text takes the press, and the focus with it: from a mouse button that is held
/// for more than 100 ms, or from a finger after 500 ms. A finger that moves before that still scrolls.
class _PressRecognizer extends TapGestureRecognizer {
  _PressRecognizer({super.debugOwner, super.preAcceptSlopTolerance, super.postAcceptSlopTolerance});

  static const _rested = Duration(milliseconds: 400);
  Timer? _resting;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (event.kind == PointerDeviceKind.mouse) {
      resolve(GestureDisposition.accepted);
    } else {
      _resting?.cancel();
      _resting = Timer(_rested, () => resolve(GestureDisposition.accepted));
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _resting?.cancel();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void dispose() {
    _resting?.cancel();
    super.dispose();
  }
}
