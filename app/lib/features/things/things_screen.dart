import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/places.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'find/find.dart';
import 'items/items_section.dart';
import 'items/list_keys.dart';
import 'pictures/place_picture.dart';
import 'places/closed_branches.dart';
import 'places/place_board.dart';
import 'places/place_list.dart';
import 'places/place_row.dart';
import 'places/place_writes.dart';
import 'places/places_states.dart';
import 'places/sortable_list.dart';
import 'scan/scan_screen.dart';

/// Things: the home as a tree, Home at the top and the rooms under it, with what is kept in Home itself.
class ThingsScreen extends ConsumerWidget {
  const ThingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final home = ref.watch(householdPlacesProvider).withChanges(ref.watch(placeChangesProvider)).data?.home;
    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellHead(
            texts.screensThingsTitle,
            eyebrow: texts.screensThingsEyebrow,
            sub: texts.screensThingsSub,
            action: home == null
                ? null
                : ShellAction(id: 'add-item', label: texts.itemsAddKey, url: '/things/items/new?place=${home.id}'),
          ),
          const ScanKey(),
          Find(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ListKeys(),
                PlaceBoard(main: const _Tree(), beside: home == null ? const SizedBox.shrink() : _AtHome(home)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What is kept in Home itself, and its picture.
class _AtHome extends StatelessWidget {
  const _AtHome(this.home);

  final Place home;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ItemsSection(
          placeId: home.id,
          title: texts.itemsHomeTitle(name: home.name),
          note: texts.itemsHomeNote,
          emptyTitle: texts.itemsHomeEmptyTitle,
          emptyText: texts.itemsHomeEmptyText,
          mark: GoRouterState.of(context).uri.queryParameters['mark'],
          addOnPhoneOnly: true,
        ),
        PlacePicture(
          place: home,
          title: texts.pictureOf(name: home.name),
        ),
      ],
    );
  }
}

/// Past this level the tree stops indenting, so that the names keep room on a phone.
const _indented = 5;

class _Tree extends ConsumerWidget {
  const _Tree();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final answer = ref.watch(householdPlacesProvider).withChanges(ref.watch(placeChangesProvider));
    final closed = ref.watch(closedBranchesProvider);
    final places = answer.data;
    final home = places?.home;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.tree',
      role: SemanticsRole.region,
      label: texts.placesTreeTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(texts.placesTreeTitle, id: 'tree'),
          PlacesNote(answer),
          if (places == null || home == null)
            PlacesNotRead(answer)
          else
            PlaceList(
              places: places,
              parent: home,
              rows: _shown(places, home, closed).toList(),
              list: (onMove, onDrop) => Semantics(
                container: true,
                explicitChildNodes: true,
                role: SemanticsRole.list,
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  role: SemanticsRole.listItem,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PlaceRow(home, inTree: true),
                      if (places.rooms.isNotEmpty) _Branch(places, home, level: 1, onMove: onMove, onDrop: onDrop),
                    ],
                  ),
                ),
              ),
              empty: Padding(
                padding: const EdgeInsets.only(top: ArcadeSpace.s4),
                child: EmptyState(texts.placesEmptyTitle, text: texts.placesEmptyText),
              ),
            ),
        ],
      ),
    );
  }

  /// The places that are drawn below Home, from top to bottom.
  Iterable<String> _shown(PlaceTree places, Place parent, Set<String> closed) sync* {
    for (final place in places.childrenOf(parent.id)) {
      yield place.id;
      if (!closed.contains(place.id)) yield* _shown(places, place, closed);
    }
  }
}

/// What is inside one place of the tree, and inside that.
class _Branch extends ConsumerWidget {
  const _Branch(this.places, this.parent, {required this.level, required this.onMove, required this.onDrop});

  final PlaceTree places;
  final Place parent;

  /// 1 for the rooms.
  final int level;
  final void Function(Place place, PlaceMove move) onMove;
  final void Function(List<String> seen, String moved, String target) onDrop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final closed = ref.watch(closedBranchesProvider);
    bool folds(Place place) => places.childrenOf(place.id).isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(top: ArcadeSpace.s2, left: level <= _indented ? 14 : 0),
      child: SortableList(
        places: places.childrenOf(parent.id),
        onMove: onMove,
        onDrop: onDrop,
        row: (place, handle, {required lifted}) => PlaceRow(
          place,
          handle: handle,
          lifted: lifted,
          inTree: true,
          fold: folds(place)
              ? ArcadeButton(
                  id: 'fold.${place.id}',
                  label: closed.contains(place.id) ? '+' : '−',
                  semanticLabel: context.l10n.placesFoldName(name: place.name),
                  expanded: !closed.contains(place.id),
                  size: ButtonSize.sm,
                  square: true,
                  onPressed: () => ref.read(closedBranchesProvider.notifier).toggle(place.id),
                )
              : null,
        ),
        below: (place) => folds(place) && !closed.contains(place.id)
            ? _Branch(places, place, level: level + 1, onMove: onMove, onDrop: onDrop)
            : null,
      ),
    );
  }
}
