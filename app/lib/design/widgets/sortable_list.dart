import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../tokens.dart';
import 'list_row.dart';

/// Where a key of the handle takes a row.
enum RowMove { up, down, first, last }

/// The order after a key of the handle of [moved], or null when it changes nothing.
List<String>? keyOrder(List<String> ids, String moved, RowMove move) {
  final from = ids.indexOf(moved);
  if (from < 0) return null;
  final last = ids.length - 1;
  final to = switch (move) {
    RowMove.up => from - 1,
    RowMove.down => from + 1,
    RowMove.first => 0,
    RowMove.last => last,
  }.clamp(0, last);
  if (to == from) return null;
  final next = [...ids]..removeAt(from);
  return next..insert(to, moved);
}

/// The order after a drop, or null when it changes nothing.
///
/// The direction comes from the order that the member saw during the drag ([seen]): a row dragged down goes after the
/// one it was dropped on, and one dragged up goes before it. That is done to the list as it is now ([latest]). A row
/// that is gone has nowhere to go.
List<String>? dropOrder(List<String> seen, List<String> latest, String moved, String target) {
  final from = seen.indexOf(moved);
  final to = seen.indexOf(target);
  if (from < 0 || to < 0 || moved == target) return null;
  if (!latest.contains(moved) || !latest.contains(target)) return null;
  final next = latest.where((id) => id != moved).toList();
  next.insert(next.indexOf(target) + (to > from ? 1 : 0), moved);
  return next.indexOf(moved) == latest.indexOf(moved) ? null : next;
}

/// Rows that the member puts in order. Each is dragged by its handle, or moved with the keys of the handle, among the
/// others of this list only.
///
/// The handle takes a finger at once, so that a drag does not scroll the page. A finger anywhere else on the row
/// scrolls.
class SortableList<T> extends StatefulWidget {
  const SortableList({
    super.key,
    required this.items,
    required this.idOf,
    required this.handleLabel,
    required this.handleHint,
    required this.onMove,
    required this.onDrop,
    required this.row,
    this.below,
  });

  /// In the order to show.
  final List<T> items;
  final String Function(T item) idOf;

  /// "Move Garage".
  final String Function(T item) handleLabel;

  /// How to use the handle, for a screen reader.
  final String handleHint;
  final void Function(T item, RowMove move) onMove;

  /// A row was dropped on the spot of another one. [seen] is the order that the member saw during the drag: a change
  /// from elsewhere does not move the rows under the pointer.
  final void Function(List<String> seen, String moved, String target) onDrop;

  /// The row of an item, with the handle that this list gives it. [lifted]: it is being dragged.
  final Widget Function(T item, Widget handle, {required bool lifted}) row;

  /// Drawn under the row of an item, and moved with it.
  final Widget? Function(T item)? below;

  @override
  State<SortableList<T>> createState() => _SortableListState<T>();
}

class _SortableListState<T> extends State<SortableList<T>> {
  /// How far the pointer goes before a press is a drag.
  static const _slop = 4.0;

  final _pile = GlobalKey();

  /// The handle that is held down, its pointer, and where the pointer went down in the list and is now in the window.
  String? _held;
  int? _pointer;
  Offset _from = Offset.zero;
  Offset _at = Offset.zero;

  /// While a row is lifted: the order the member sees, how far the row has moved, and the spot it would drop on.
  List<String>? _seen;
  double _moved = 0;
  int _spot = 0;
  EdgeDraggingAutoScroller? _scroller;
  ScrollPosition? _page;

  String _id(T item) => widget.idOf(item);

  List<T> get _shown => switch (_seen) {
    final seen? => [for (final id in seen) ...widget.items.where((item) => _id(item) == id)],
    null => widget.items,
  };

  RenderBox get _box => _pile.currentContext!.findRenderObject()! as RenderBox;

  @override
  void didUpdateWidget(SortableList<T> old) {
    super.didUpdateWidget(old);
    if (_held != null && !widget.items.any((item) => _id(item) == _held)) _end();
  }

  @override
  void dispose() {
    _end();
    super.dispose();
  }

  void _onDown(String id, PointerDownEvent event) {
    if (_pointer != null || (event.kind == PointerDeviceKind.mouse && event.buttons != kPrimaryButton)) return;
    setState(() {
      _held = id;
      _pointer = event.pointer;
      _at = event.position;
      _from = _box.globalToLocal(event.position);
    });
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _at = event.position;
    if (_seen == null) {
      if ((_box.globalToLocal(_at) - _from).distance < _slop) return;
      _seen = [for (final item in widget.items) _id(item)];
      HardwareKeyboard.instance.addHandler(_onKey);
      final page = Scrollable.of(context);
      _page = page.position..addListener(_follow);
      _scroller = EdgeDraggingAutoScroller(page, velocityScalar: 50, onScrollViewScrolled: _follow);
    }
    _follow();
  }

  /// The row goes with the pointer, also while the page scrolls under it near an edge of the window.
  void _follow() {
    if (!mounted || _seen == null) return;
    setState(() {
      _moved = _box.globalToLocal(_at).dy - _from.dy;
      _spot = _nearest();
    });
    _scroller?.startAutoScrollIfNecessary(Rect.fromCenter(center: _at, width: 1, height: 64));
  }

  /// The spot whose middle is closest to the middle of the lifted row.
  int _nearest() {
    final items = _shown;
    final spots = _spots();
    final own = items.indexWhere((item) => _id(item) == _held);
    if (own < 0 || spots.length != items.length) return own;
    final middle = spots[own].center.dy + _moved;
    var nearest = own;
    for (final (at, spot) in spots.indexed) {
      if ((spot.center.dy - middle).abs() < (spots[nearest].center.dy - middle).abs()) nearest = at;
    }
    return nearest;
  }

  /// Where the rows stand when none is dragged, with what is below each.
  List<Rect> _spots() {
    final spots = <Rect>[];
    final pile = _box as RenderFlex;
    for (var child = pile.firstChild; child != null; child = pile.childAfter(child)) {
      spots.add((child.parentData! as FlexParentData).offset & child.size);
    }
    return spots;
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final seen = _seen;
    final moved = _held;
    final onto = seen == null ? null : _shown.elementAtOrNull(_spot);
    final target = onto == null ? null : _id(onto);
    setState(_end);
    if (moved != null && target != null && target != moved) widget.onDrop(seen!, moved, target);
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) setState(_end);
  }

  /// Escape puts the row back.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape) return false;
    setState(_end);
    return true;
  }

  void _end() {
    if (_seen != null) HardwareKeyboard.instance.removeHandler(_onKey);
    _page?.removeListener(_follow);
    _page = null;
    _scroller?.stopAutoScroll();
    _scroller = null;
    _held = _pointer = _seen = null;
    _moved = 0;
  }

  /// How far each row is from its place: the lifted one goes with the pointer, the others make room for it.
  double _shift(int at, int lifted, double room) {
    if (_seen == null || lifted < 0) return 0;
    if (at == lifted) return _moved;
    if (at > lifted && at <= _spot) return -room;
    if (at < lifted && at >= _spot) return room;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final items = _shown;
    if (items.isEmpty) return const SizedBox.shrink();
    final lifted = _seen == null ? -1 : items.indexWhere((item) => _id(item) == _held);
    final room = lifted < 0 ? 0.0 : (_spots().elementAtOrNull(lifted)?.height ?? 0) + ArcadeSpace.s2;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.list,
      child: _Pile(
        key: _pile,
        onTop: lifted,
        children: [
          for (final (at, item) in items.indexed)
            Semantics(
              key: ValueKey(_id(item)),
              container: true,
              explicitChildNodes: true,
              role: SemanticsRole.listItem,
              child: TweenAnimationBuilder(
                tween: Tween(end: _shift(at, lifted, room)),
                // The rows that make room slide. The lifted one stays under the pointer, and a drop is there at once.
                duration: _seen == null || at == lifted || context.reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                curve: Curves.ease,
                builder: (context, shift, child) => Transform.translate(offset: Offset(0, shift), child: child),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    widget.row(item, _handle(item), lifted: at == lifted),
                    ?widget.below?.call(item),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _handle(T item) => Listener(
    onPointerDown: (event) => _onDown(_id(item), event),
    onPointerMove: _onMove,
    onPointerUp: _onUp,
    onPointerCancel: _onCancel,
    child: RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        // Before the scroll of the page can take the finger.
        EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
          () => EagerGestureRecognizer(
            supportedDevices: const {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
          ),
          (_) {},
        ),
      },
      child: HandleKey(
        id: _id(item),
        label: widget.handleLabel(item),
        hint: widget.handleHint,
        held: _held == _id(item),
        onMove: (step) => widget.onMove(item, step < 0 ? RowMove.up : RowMove.down),
        onMoveToEnd: (step) => widget.onMove(item, step < 0 ? RowMove.first : RowMove.last),
      ),
    ),
  );
}

/// A column that draws one of its children over the others.
class _Pile extends Column {
  const _Pile({super.key, required this.onTop, super.children})
    : super(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: ArcadeSpace.s2);

  /// The place of that child, or -1.
  final int onTop;

  @override
  RenderFlex createRenderObject(BuildContext context) => _RenderPile(
    direction: direction,
    mainAxisSize: mainAxisSize,
    crossAxisAlignment: crossAxisAlignment,
    textDirection: getEffectiveTextDirection(context),
    spacing: spacing,
  )..onTop = onTop;

  @override
  void updateRenderObject(BuildContext context, covariant _RenderPile renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject.onTop = onTop;
  }
}

class _RenderPile extends RenderFlex {
  _RenderPile({
    required super.direction,
    required super.mainAxisSize,
    required super.crossAxisAlignment,
    required super.textDirection,
    required super.spacing,
  });

  int _onTop = -1;
  set onTop(int value) {
    if (value == _onTop) return;
    _onTop = value;
    markNeedsPaint();
  }

  @override
  void defaultPaint(PaintingContext context, Offset offset) {
    RenderBox? last;
    var at = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (at++ == _onTop) {
        last = child;
      } else {
        context.paintChild(child, (child.parentData! as FlexParentData).offset + offset);
      }
    }
    if (last != null) context.paintChild(last, (last.parentData! as FlexParentData).offset + offset);
  }
}
