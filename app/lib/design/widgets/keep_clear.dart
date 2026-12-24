import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Scrolls a control inside it into view, with room for its ring, by the smallest move: when it takes the focus, and when
/// it was pressed while a part of it was hidden. A press moves nothing before it is over, so that the control does not go
/// away from under the pointer.
///
/// `ShellPage` puts it around a form whose keys are pinned: the page ends above them, so what is in view is clear of
/// them.
class KeepClear extends StatefulWidget {
  const KeepClear({super.key, required this.child});

  final Widget child;

  @override
  State<KeepClear> createState() => _KeepClearState();
}

class _KeepClearState extends State<KeepClear> {
  FocusNode? _last;
  PointerDownEvent? _press;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    final node = FocusManager.instance.primaryFocus;
    if (node == _last) return;
    _last = node;
    if (_press == null) _revealSoon();
  }

  void _onUp(PointerUpEvent event) {
    final press = _press;
    if (press?.pointer != event.pointer) return;
    _press = null;
    // A scroll, or a selection of text.
    if ((event.position - press!.position).distance < kTouchSlop) _revealSoon(at: press.position);
  }

  /// After the frame: a finger gives the focus at the end of its press, and a note may just have come above the control.
  void _revealSoon({Offset? at}) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _press == null) _reveal(at);
      })
      ..scheduleFrame();
  }

  void _reveal(Offset? at) {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || !focused.mounted) return;
    var isInside = false;
    focused.visitAncestorElements((ancestor) => !(isInside = ancestor == context));
    final box = focused.findRenderObject();
    if (!isInside || box is! RenderBox || !box.hasSize) return;
    // The node of a field is around its text only: its border and its ring are further out.
    final isField = focused.findAncestorWidgetOfExactType<EditableText>() != null;
    final place = (Offset.zero & box.size).inflate(isField ? 20 : 8);
    // A press on blank space or on a hint.
    if (at != null && !place.contains(box.globalToLocal(at))) return;
    box.showOnScreen(rect: place);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => _press = event,
    onPointerUp: _onUp,
    onPointerCancel: (_) => _press = null,
    child: widget.child,
  );
}
