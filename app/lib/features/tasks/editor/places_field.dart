import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/place_tree.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import '../../things/items/row_focus.dart';
import '../../things/place_picker/place_picker.dart';

/// The most places that a task can be at.
const taskPlacesLimit = 10;

/// Where a task is done: a row for each place, with a key that takes it away, and the key that opens the place choice.
class PlacesField extends StatefulWidget {
  const PlacesField({
    super.key,
    required this.ids,
    required this.places,
    required this.busy,
    required this.focusNode,
    required this.onAdd,
    required this.onRemove,
  });

  /// What is chosen, in the order to show. Each is in [places].
  final List<String> ids;
  final PlaceTree places;
  final bool busy;

  /// The focus of the key that opens the choice.
  final FocusNode focusNode;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  @override
  State<PlacesField> createState() => _PlacesFieldState();
}

class _PlacesFieldState extends State<PlacesField> {
  final _place = FocusPlace.placeNode('the places of a task');

  @override
  void didUpdateWidget(PlacesField old) {
    super.didUpdateWidget(old);
    // Between two rows, RowFocus moves the focus. With the last one it goes to the key.
    if (old.ids.isNotEmpty && widget.ids.isEmpty && _place.hasFocus && !widget.focusNode.hasFocus) {
      moveKeyboard(widget.focusNode, scope: _place);
    }
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final texts = context.l10n;
    final chosen = await showPlacePicker(
      context,
      title: texts.pickerChooseTitle,
      // Beside the last one: two offices often stand in the same place.
      start: switch (widget.ids.lastOrNull) {
        final last? => widget.places.find(last)?.parentId,
        null => null,
      },
      confirmLabel: (_) => texts.pickerChooseHere,
      refusal: (here, _) => here.parentId == null
          ? texts.pickerPlaceHome
          : widget.ids.contains(here.id)
          ? texts.pickerPlaceOnTask
          : null,
      keyNote: (place) => widget.ids.contains(place.id) ? texts.pickerPlaceChosen : null,
    );
    if (chosen == null || !mounted) return;
    widget.onAdd(chosen.id);
    announce(texts.screensEditorPlacesAdded(name: chosen.name));
  }

  void _remove(Place place) {
    widget.onRemove(place.id);
    announce(context.l10n.screensEditorPlacesRemoved(name: place.name));
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final isFull = widget.ids.length >= taskPlacesLimit;
    return FocusPlace(
      node: _place,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        identifier: 'section.task-places',
        label: texts.screensEditorPlaces,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(child: ArcadeText(texts.screensEditorPlaces, style: context.type.fieldLabel)),
            const SizedBox(height: 6),
            RowFocus(
              rows: widget.ids,
              child: widget.ids.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: ArcadeSpace.s3),
                      child: RowList(
                        children: [
                          for (final id in widget.ids)
                            if (widget.places.find(id) case final place?)
                              RowFocusRow(key: ValueKey(id), id: id, child: _row(texts, place)),
                        ],
                      ),
                    ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                child: ArcadeButton(
                  id: 'places.choose',
                  label: texts.screensEditorPlacesKey,
                  variant: ButtonVariant.secondary,
                  // Full, it is off but keeps the focus.
                  busy: widget.busy || isFull,
                  focusNode: widget.focusNode,
                  onPressed: () => unawaited(_choose()),
                ),
              ),
            ),
            NoteRegion(
              id: 'places.full',
              gap: 6,
              child: isFull ? Note(texts.screensEditorPlacesFull, look: NoteLook.line) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(AppLocalizations texts, Place place) {
    final path = widget.places.pathTo(place.id);
    return ArcadeRow(
      id: 'task-place.${place.id}',
      name: place.name,
      // The name stands above it.
      lines: [pathText(path.take(path.length - 1).map((step) => step.name))],
      keys: [
        ArcadeButton(
          id: 'task-place.remove.${place.id}',
          label: texts.screensEditorItemsRemoveKey,
          semanticLabel: texts.screensEditorPlacesRemoveName(name: place.name),
          size: ButtonSize.sm,
          tallTarget: true,
          busy: widget.busy,
          onPressed: () => _remove(place),
        ),
      ],
    );
  }
}
