import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import '../../../design/design.dart';
import '../items/row_focus.dart';
import '../say.dart';
import 'add_place_form.dart';
import 'place_orders.dart';
import 'place_rules.dart';
import 'place_writes.dart';
import 'sortable_list.dart';

/// The places inside [parent] with all that belongs to them: the note about an order that was not saved, and the form
/// that adds a place. The tree of Things and the page of a place both have it.
class PlaceList extends ConsumerStatefulWidget {
  const PlaceList({
    super.key,
    required this.places,
    required this.parent,
    required this.rows,
    required this.list,
    this.empty,
  });

  /// As they are on screen.
  final PlaceTree places;
  final Place parent;

  /// The ids of all the rows of [list], from top to bottom.
  final List<String> rows;

  /// Its [SortableList]s get these two.
  final Widget Function(
    void Function(Place place, PlaceMove move) onMove,
    void Function(List<String> seen, String moved, String target) onDrop,
  )
  list;

  /// Shown under the list, when there is no place.
  final Widget? empty;

  @override
  ConsumerState<PlaceList> createState() => _PlaceListState();
}

class _PlaceListState extends ConsumerState<PlaceList> {
  final _add = GlobalKey<AddPlaceFormState>();
  late final PlaceOrders _orders;
  OrderProblem? _problem;

  /// The reads that landed since the note came. The first is the one that the failure asked for.
  int _reads = 0;

  @override
  void initState() {
    super.initState();
    _orders = ref.read(placeOrdersProvider.notifier);
  }

  @override
  void dispose() {
    // An order that waits is not lost with the screen. Later, because no provider may change while widgets go.
    scheduleMicrotask(() => unawaited(_orders.flush()));
    super.dispose();
  }

  void _onOrders(OrderProblem? _, OrderProblem? now) => setState(() {
    _problem = now;
    _reads = 0;
  });

  void _onRead(int? _, int _) {
    if (_problem == null) return;
    _reads += 1;
    if (_reads >= 2) setState(() => _problem = null);
  }

  void _move(Place place, PlaceMove move) {
    final parentId = place.parentId!;
    final ids = _idsIn(parentId);
    final from = ids.indexOf(place.id);
    if (from < 0) return;
    final last = ids.length - 1;
    final to = switch (move) {
      PlaceMove.up => from - 1,
      PlaceMove.down => from + 1,
      PlaceMove.first => 0,
      PlaceMove.last => last,
    }.clamp(0, last);
    if (to == from) return;
    _send(parentId, ids..insert(to, ids.removeAt(from)), place.id);
  }

  void _drop(List<String> seen, String moved, String target) {
    final parentId = _places.find(moved)?.parentId;
    if (parentId == null) return;
    final next = dropOrder(seen, _idsIn(parentId), moved, target);
    if (next != null) _send(parentId, next, moved);
  }

  /// As they are now: a second press can come before the next frame.
  PlaceTree get _places =>
      ref.read(householdPlacesProvider).withChanges(ref.read(placeChangesProvider)).data ?? widget.places;

  List<String> _idsIn(String parentId) => [for (final place in _places.childrenOf(parentId)) place.id];

  void _send(String parentId, List<String> ids, String moved) {
    _orders.order(parentId, ids);
    say(
      context,
      context.l10n.placesOrdered(
        name: widget.places.find(moved)?.name ?? '',
        position: '${ids.indexOf(moved) + 1}',
        total: '${ids.length}',
      ),
    );
    // A key can take the row out of the window.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusManager.instance.primaryFocus?.context?.findRenderObject()?.showOnScreen();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen<OrderProblem?>(placeOrdersProvider, _onOrders)
      ..listen(householdPlacesProvider.select((answer) => answer.readNumber), _onRead);
    final texts = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowFocus(rows: widget.rows, onNone: () => _add.currentState?.takeFocus(), child: widget.list(_move, _drop)),
        if (widget.places.childrenOf(widget.parent.id).isEmpty) ?widget.empty,
        NoteRegion(
          id: 'order',
          gap: ArcadeSpace.s3,
          child: switch (_problem) {
            OrderProblem.placesChanged => Note(texts.placesReorderChanged, look: NoteLook.field),
            OrderProblem.failed => Note(texts.placesReorderFailed, look: NoteLook.field),
            null => null,
          },
        ),
        if (widget.places.pathTo(widget.parent.id).length < pathLimit)
          AddPlaceForm(key: _add, parent: widget.parent, onAdded: () => setState(() => _problem = null))
        else
          Padding(
            padding: const EdgeInsets.only(top: ArcadeSpace.s3),
            child: Note(texts.placesFull, look: NoteLook.field),
          ),
      ],
    );
  }
}
