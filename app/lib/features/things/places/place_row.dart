import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../design/design.dart';
import '../items/row_focus.dart';

/// The row of a place, in the tree and on the page of the place that holds it. Its name opens its page.
class PlaceRow extends StatelessWidget {
  const PlaceRow(this.place, {super.key, this.handle, this.fold, this.inTree = false, this.lifted = false});

  final Place place;

  /// Null for Home, which does not move.
  final Widget? handle;

  /// The key that folds what is inside.
  final Widget? fold;

  /// Without a [fold] key, the row leaves the room of one, so that the names in the tree all have the same width.
  final bool inTree;

  /// It is being dragged.
  final bool lifted;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final address = '/things/${place.id}';
    return RowFocusRow(
      id: place.id,
      child: DecoratedBox(
        decoration: BoxDecoration(
          boxShadow: [
            if (lifted) BoxShadow(color: colors.stateSlab, offset: const Offset(ArcadeDepth.sm, ArcadeDepth.sm)),
          ],
        ),
        child: ArcadeRow(
          id: 'place.${place.id}',
          name: place.name,
          url: address,
          onOpen: () => context.go(address),
          dense: true,
          edge: lifted
              ? colors.stateLit
              : handle == null
              ? colors.stateSlab
              : null,
          leading: handle,
          keys: [
            // At the edge of the row: its slab stands in the row's own room, not in one that is kept for it.
            if (fold ?? (inTree ? const SizedBox(width: 36) : null) case final fold?)
              Bleed(
                by: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                child: fold,
              ),
          ],
        ),
      ),
    );
  }
}
