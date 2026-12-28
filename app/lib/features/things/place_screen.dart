import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/places.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/write.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import '../tasks/place_tasks.dart';
import 'gone.dart';
import 'items/items_section.dart';
import 'pictures/place_picture.dart';
import 'place_picker/place_picker.dart';
import 'places/place_board.dart';
import 'places/place_list.dart';
import 'places/place_path.dart';
import 'places/place_row.dart';
import 'places/place_rules.dart';
import 'places/place_words.dart';
import 'places/place_writes.dart';
import 'places/places_states.dart';
import 'places/rename_place_form.dart';

/// One place, Home included: its path, its keys, its items and the places inside it.
class PlaceScreen extends ConsumerStatefulWidget {
  const PlaceScreen({super.key, required this.placeId});

  final String placeId;

  @override
  ConsumerState<PlaceScreen> createState() => _PlaceScreenState();
}

class _PlaceScreenState extends ConsumerState<PlaceScreen> {
  /// The places as they were when the member confirmed a delete here. The page shows them until it goes up a level: a
  /// read can take the place away before the delete is answered.
  PlaceTree? _held;

  /// Sends the delete that the member has confirmed.
  Future<Outcome<void>> _delete(PlaceTree places) async {
    setState(() => _held = places);
    final outcome = await ref.read(placeWritesProvider).delete(widget.placeId);
    if (mounted && outcome is! Done) setState(() => _held = null);
    return outcome;
  }

  @override
  Widget build(BuildContext context) {
    final answer = ref.watch(householdPlacesProvider).withChanges(ref.watch(placeChangesProvider));
    final places = _held ?? answer.data;
    final place = places?.find(widget.placeId);
    // One level up, as in the path above the name. Things has the rooms, and Home itself.
    final parent = switch (place?.parentId) {
      final id? => places?.find(id),
      null => null,
    };
    return ShellPage(
      onBack: () => context.go(parent?.parentId == null ? '/things' : '/things/${parent!.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlacesNote(answer),
          if (places == null)
            PlacesNotRead(answer)
          else if (place != null)
            _Page(places, place, delete: () => _delete(places))
          // A place that somebody has just added can be missing until the next answer.
          else if (answer.reading && answer.failure == null)
            LoadingLine(context.l10n.placesLoading, id: 'places')
          else
            Gone(id: 'things', title: context.l10n.placesGone, action: context.l10n.placesGoneAction),
        ],
      ),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page(this.places, this.place, {required this.delete});

  final PlaceTree places;
  final Place place;
  final Future<Outcome<void>> Function() delete;

  @override
  Widget build(BuildContext context) {
    final path = places.pathTo(place.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlacePathLinks(path: path.sublist(0, path.length - 1)),
        _Head(places, place, delete: delete),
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
              _Inside(places, place),
              // No task is at Home.
              if (place.parentId != null) PlaceTasks(place.id),
              PlacePicture(place: place),
            ],
          ),
        ),
      ],
    );
  }
}

/// What the place is, its name and its keys.
class _Head extends ConsumerStatefulWidget {
  const _Head(this.places, this.place, {required this.delete});

  final PlaceTree places;
  final Place place;
  final Future<Outcome<void>> Function() delete;

  @override
  ConsumerState<_Head> createState() => _HeadState();
}

class _HeadState extends ConsumerState<_Head> {
  final _renameKey = FocusNode(debugLabel: 'Rename');
  bool _renaming = false;

  /// Why the place cannot be deleted: a place inside it would meet its own name one level up.
  String? _blocked;

  PlaceTree get _places => widget.places;
  Place get _place => widget.place;

  /// Null for Home.
  Place? get _parent => switch (_place.parentId) {
    final id? => _places.find(id),
    null => null,
  };

  @override
  void dispose() {
    _renameKey.dispose();
    super.dispose();
  }

  void _rename() => setState(() {
    _blocked = null;
    _renaming = true;
  });

  void _closeRename() {
    setState(() => _renaming = false);
    // The key comes back in this frame, and the field that has the focus goes.
    moveKeyboard(_renameKey, scope: _renameKey);
  }

  Future<void> _move() async {
    setState(() => _blocked = null);
    final name = _place.name;
    var moved = false;
    final to = await showPlaceMove(
      context,
      placeId: _place.id,
      send: (to) async {
        final outcome = await ref.read(placeWritesProvider).move(_place.id, parentId: to.id);
        moved = outcome is Done;
        // A place that somebody deleted meanwhile is no problem of the choice: the page says that it is gone.
        if (outcome is! Refused<Place> || outcome.code == 'place_not_found' || !mounted) return null;
        return placeMoveRefusal(context.l10n, outcome, name: name, to: to);
      },
    );
    if (to != null && moved && mounted) announce(context.l10n.placesMoved(name: name, parent: to.name));
  }

  Future<void> _delete(Place parent) async {
    final texts = context.l10n;
    final name = _place.name;
    final clash = clashOnDelete(_places, _place.id);
    setState(
      () => _blocked = clash == null
          ? null
          : texts.placesDeleteBlocked(name: name, parent: parent.name, child: clash.name),
    );
    if (clash != null) return;
    final isRoom = parent.parentId == null;
    final isFull = _places.childrenOf(_place.id).isNotEmpty;
    final deleted = await confirmWrite(
      context,
      id: 'delete',
      barLabel: texts.placesDeleteBar,
      title: texts.placesDeleteTitle(name: name),
      text: switch ((isRoom, isFull)) {
        (true, true) => texts.placesDeleteRoomFull(parent: parent.name),
        (true, false) => texts.placesDeleteRoom(parent: parent.name),
        (false, true) => texts.placesDeletePlaceFull(parent: parent.name),
        (false, false) => texts.placesDeletePlace(parent: parent.name),
      },
      keepLabel: texts.placesKeepKey,
      confirmLabel: texts.placesDeleteKey,
      failedText: texts.placesNoteFailed,
      send: () async {
        final outcome = await widget.delete();
        if (outcome case Refused(code: 'moved_up_name_taken')) {
          if (mounted) {
            setState(() => _blocked = texts.placesDeleteBlockedUnknown(name: name, parent: parent.name));
          }
          // To try again cannot help: the dialog closes, and the page says why.
          return const Dropped<void>();
        }
        return outcome;
      },
    );
    if (!deleted || !mounted) return;
    announce(texts.placesDeleted(name: name));
    // The address of a place that is gone does not stay behind the back key.
    Router.neglect(context, () => context.go('/things/${parent.id}'));
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final parent = _parent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SmallLabel(
          parent == null
              ? texts.placesKindHome
              : parent.parentId == null
              ? texts.placesKindRoom
              : texts.placesKindPlace,
          tint: Tint.yellow,
        ),
        const SizedBox(height: 10),
        // Still there during a rename: the document has its title from it.
        Offstage(
          offstage: _renaming,
          child: ScreenHeading(
            title: _place.name,
            child: Heading(_place.name, look: HeadingLook.h1, id: 'page'),
          ),
        ),
        if (_renaming)
          RenamePlaceForm(place: _place, parentName: parent?.name ?? '', onClose: _closeRename)
        else
          _keys(texts, parent),
        NoteRegion(
          id: 'place',
          gap: ArcadeSpace.s3,
          child: _blocked == null ? null : Note(_blocked!, look: NoteLook.field),
        ),
      ],
    );
  }

  Widget _keys(AppLocalizations texts, Place? parent) {
    final label = '/things/${_place.id}/label';
    return Padding(
      padding: const EdgeInsets.only(top: ArcadeSpace.s4, right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: ArcadeSpace.s3,
        runSpacing: ArcadeSpace.s3,
        children: [
          ArcadeButton(
            id: 'rename',
            label: texts.placesRenameKey,
            size: ButtonSize.sm,
            focusNode: _renameKey,
            onPressed: _rename,
          ),
          if (parent != null)
            ArcadeButton(
              id: 'move',
              label: texts.placesMoveKey,
              size: ButtonSize.sm,
              onPressed: () => unawaited(_move()),
            ),
          ArcadeButton.link(
            id: 'label',
            label: texts.placesLabelKey,
            url: label,
            size: ButtonSize.sm,
            onPressed: () => context.go(label),
          ),
          if (parent != null)
            ArcadeButton(
              id: 'delete',
              label: texts.placesDeleteKey,
              variant: ButtonVariant.discard,
              size: ButtonSize.sm,
              onPressed: () => unawaited(_delete(parent)),
            ),
        ],
      ),
    );
  }
}

/// The places directly inside this one.
class _Inside extends StatelessWidget {
  const _Inside(this.places, this.place);

  final PlaceTree places;
  final Place place;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final inside = places.childrenOf(place.id);
    return PageSection(
      id: 'inside',
      label: texts.placesInsideTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(texts.placesInsideTitle, id: 'inside'),
          PlaceList(
            places: places,
            parent: place,
            rows: [for (final child in inside) child.id],
            list: (onMove, onDrop) => SortableList(
              items: inside,
              idOf: (place) => place.id,
              handleLabel: (place) => context.l10n.placesHandleName(name: place.name),
              handleHint: context.l10n.placesHandleHelp,
              onMove: onMove,
              onDrop: onDrop,
              row: (child, handle, {required lifted}) => PlaceRow(child, handle: handle, lifted: lifted),
            ),
            empty: ArcadeText(texts.placesNoneInside, style: context.type.bodyDim),
          ),
        ],
      ),
    );
  }
}
