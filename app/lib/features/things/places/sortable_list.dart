import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';

/// Where a key of the handle takes a place.
enum PlaceMove { up, down, first, last }

/// The places inside one place. Each is dragged by its handle, or moved with the keys of the handle, among the others
/// of this list only.
///
/// The handle takes a finger at once, so that a drag does not scroll the page. A finger anywhere else on the row
/// scrolls.
class SortableList extends StatefulWidget {
  const SortableList({
    super.key,
    required this.places,
    required this.onMove,
    required this.onDrop,
    required this.row,
    this.below,
  });

  /// In the order to show.
  final List<Place> places;
  final void Function(Place place, PlaceMove move) onMove;

  /// A row was dropped on the spot of another one. [seen] is the order that the member saw during the drag: a change
  /// from elsewhere does not move the rows under the pointer.
  final void Function(List<String> seen, String moved, String target) onDrop;

  /// The row of a place, with the handle that this list gives it. [lifted]: it is being dragged.
  final Widget Function(Place place, Widget handle, {required bool lifted}) row;

  /// Drawn under the row of a place, and moved with it.
  final Widget? Function(Place place)? below;

  @override
  State<SortableList> createState() => _SortableListState();
}

class _SortableListState extends State<SortableList> {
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

  List<Place> get _shown => switch (_seen) {
    final seen? => [for (final id in seen) ...widget.places.where((place) => place.id == id)],
    null => widget.places,
  };

  RenderBox get _box => _pile.currentContext!.findRenderObject()! as RenderBox;

  @override
  void didUpdateWidget(SortableList old) {
    super.didUpdateWidget(old);
    if (_held != null && !widget.places.any((place) => place.id == _held)) _end();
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
      _seen = [for (final place in widget.places) place.id];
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
    final places = _shown;
    final spots = _spots();
    final own = places.indexWhere((place) => place.id == _held);
    if (own < 0 || spots.length != places.length) return own;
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
    final target = seen == null ? null : _shown.elementAtOrNull(_spot)?.id;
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
    final places = _shown;
    if (places.isEmpty) return const SizedBox.shrink();
    final lifted = _seen == null ? -1 : places.indexWhere((place) => place.id == _held);
    final room = lifted < 0 ? 0.0 : (_spots().elementAtOrNull(lifted)?.height ?? 0) + ArcadeSpace.s2;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.list,
      child: _Pile(
        key: _pile,
        onTop: lifted,
        children: [
          for (final (at, place) in places.indexed)
            Semantics(
              key: ValueKey(place.id),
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
                    widget.row(place, _handle(place), lifted: at == lifted),
                    ?widget.below?.call(place),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _handle(Place place) => Listener(
    onPointerDown: (event) => _onDown(place.id, event),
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
        id: place.id,
        label: context.l10n.placesHandleName(name: place.name),
        hint: context.l10n.placesHandleHelp,
        held: _held == place.id,
        onMove: (step) => widget.onMove(place, step < 0 ? PlaceMove.up : PlaceMove.down),
        onMoveToEnd: (step) => widget.onMove(place, step < 0 ? PlaceMove.first : PlaceMove.last),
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
