import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/places.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'items/items_section.dart';
import 'pictures/place_picture.dart';
import 'places/kept_focus.dart';
import 'places/place_board.dart';
import 'places/place_gone.dart';
import 'places/place_path.dart';
import 'places/place_row.dart';
import 'places/places_states.dart';
import 'places/sortable_list.dart';

/// The most places that a path can hold, Home included.
const _pathLimit = 10; // STAND-IN: `pathLimit` of core/household/place_tree.dart.

/// One place, Home included: its path, its keys, its items and the places inside it.
class PlaceScreen extends ConsumerWidget {
  const PlaceScreen({super.key, required this.placeId});

  final String placeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final answer = ref.watch(householdPlacesProvider);
    final places = answer.data;
    final place = places?.find(placeId);
    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlacesNote(answer),
          if (places == null)
            PlacesNotRead(answer)
          else if (place != null)
            _Page(places, place)
          // A place that somebody has just added can be missing until the next answer.
          else if (answer.reading && answer.failure == null)
            LoadingLine(context.l10n.placesLoading, id: 'places')
          else
            const PlaceGone(),
        ],
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page(this.places, this.place);

  final PlaceTree places;
  final Place place;

  @override
  Widget build(BuildContext context) {
    final path = places.pathTo(place.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlacePathLinks(path: path.sublist(0, path.length - 1)),
        _Head(place, depth: path.length),
        const SizedBox(height: ArcadeSpace.s5),
        PlaceBoard(
          main: ItemsSection(
            placeId: place.id,
            title: context.l10n.itemsHereTitle,
            emptyTitle: context.l10n.itemsEmptyTitle,
            emptyText: context.l10n.itemsEmptyText,
            mark: GoRouterState.of(context).uri.queryParameters['mark'],
          ),
          beside: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Inside(places, place, depth: path.length),
              PlacePicture(place: place),
            ],
          ),
        ),
      ],
    );
  }
}

/// What the place is, its name and its keys.
class _Head extends StatelessWidget {
  const _Head(this.place, {required this.depth});

  final Place place;

  /// How many places its path holds: 1 for Home, 2 for a room.
  final int depth;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final label = '/things/${place.id}/label';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SmallLabel(switch (depth) {
          1 => texts.placesKindHome,
          2 => texts.placesKindRoom,
          _ => texts.placesKindPlace,
        }, tint: Tint.yellow),
        const SizedBox(height: 10),
        ScreenHeading(
          title: place.name,
          child: Heading(place.name, look: HeadingLook.h1, id: 'page'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: ArcadeSpace.s4, right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: ArcadeSpace.s3,
            runSpacing: ArcadeSpace.s3,
            children: [
              // STAND-IN: Rename, Move and Delete are off until what they open is written.
              ArcadeButton(id: 'rename', label: texts.placesRenameKey, size: ButtonSize.sm, onPressed: null),
              if (depth > 1) ArcadeButton(id: 'move', label: texts.placesMoveKey, size: ButtonSize.sm, onPressed: null),
              ArcadeButton.link(
                id: 'label',
                label: texts.placesLabelKey,
                url: label,
                size: ButtonSize.sm,
                onPressed: () => context.go(label),
              ),
              if (depth > 1)
                ArcadeButton(
                  id: 'delete',
                  label: texts.placesDeleteKey,
                  variant: ButtonVariant.discard,
                  size: ButtonSize.sm,
                  onPressed: null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The places directly inside this one.
class _Inside extends StatelessWidget {
  const _Inside(this.places, this.place, {required this.depth});

  final PlaceTree places;
  final Place place;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final inside = places.childrenOf(place.id);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.inside',
      role: SemanticsRole.region,
      label: texts.placesInsideTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(texts.placesInsideTitle, id: 'inside'),
          KeptFocus(
            rows: [for (final child in inside) child.id],
            onNone: () {}, // STAND-IN: the field that adds a place takes the focus.
            child: SortableList(
              places: inside,
              // STAND-IN: the order is sent by the queue that is not written yet.
              onMove: (place, move) {},
              onDrop: (seen, moved, target) {},
              row: (child, handle, {required lifted}) => PlaceRow(child, handle: handle, lifted: lifted),
            ),
          ),
          if (inside.isEmpty) ArcadeText(texts.placesNoneInside, style: context.type.bodyDim),
          // STAND-IN: the note about an order that was not saved, then the form that adds a place.
          if (depth >= _pathLimit)
            Padding(
              padding: const EdgeInsets.only(top: ArcadeSpace.s3),
              child: Note(texts.placesFull, look: NoteLook.field),
            ),
        ],
      ),
    );
  }
}
