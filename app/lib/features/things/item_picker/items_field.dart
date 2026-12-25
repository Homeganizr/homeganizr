import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/format/format.dart';
import '../../../core/household/place_tree.dart';
import '../../../core/household/today.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import '../items/expiry.dart';
import '../items/items_queries.dart';
import '../items/row_focus.dart';
import 'item_picker.dart';

/// The most items that a task can name.
const taskItemsLimit = 20;

/// The items that a task needs: a row for each, which opens the item and has a key that takes it away, and the key that
/// opens the item choice.
///
/// What a row says always comes from the newest read: from the task for the items in [saved], and from the item itself
/// for one that the task does not name yet.
class ItemsField extends ConsumerStatefulWidget {
  const ItemsField({
    super.key,
    required this.ids,
    required this.saved,
    required this.known,
    required this.places,
    required this.start,
    required this.today,
    required this.busy,
    required this.focusNode,
    required this.onAdd,
    required this.onRemove,
    required this.onGone,
  });

  /// What is chosen, in the order to show.
  final List<String> ids;

  /// The items of the task as it was last read.
  final List<LocatedItem> saved;

  /// What is known of an item until it is read itself: from an earlier read of the task or from the choice.
  final Map<String, LocatedItem> known;
  final PlaceTree places;

  /// The place that the choice opens at.
  final String? start;

  /// The household's day, for a device that does not know its time zone.
  final String today;
  final bool busy;

  /// The focus of the key that opens the choice.
  final FocusNode focusNode;
  final ValueChanged<LocatedItem> onAdd;
  final ValueChanged<String> onRemove;

  /// Somebody deleted this item.
  final ValueChanged<String> onGone;

  @override
  ConsumerState<ItemsField> createState() => _ItemsFieldState();
}

class _ItemsFieldState extends ConsumerState<ItemsField> {
  final _place = FocusPlace.placeNode('the items of a task');

  @override
  void didUpdateWidget(ItemsField old) {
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
    final item = await showItemPicker(context, start: widget.start, chosen: widget.ids.toSet());
    if (item == null || !mounted) return;
    widget.onAdd(item);
    announce(texts.screensEditorItemsAdded(name: item.name));
  }

  void _remove(LocatedItem item) {
    widget.onRemove(item.id);
    announce(context.l10n.screensEditorItemsRemoved(name: item.name));
  }

  /// The item as it is now. Null: nothing is known of it yet.
  LocatedItem? _itemOf(String id) {
    for (final item in widget.saved) {
      if (item.id == id) return item;
    }
    final own = oneItemProvider(id);
    ref.listen(own, (_, now) {
      if (now.failure case ServerMessage(status: 404)) widget.onGone(id);
    });
    final known = widget.known[id];
    final read = ref.watch(own).data;
    if (read == null) return known;
    final path = [for (final place in widget.places.pathTo(read.placeId)) PathPlace(id: place.id, name: place.name)];
    return LocatedItem(
      id: id,
      placeId: read.placeId,
      name: read.name,
      quantity: read.quantity,
      minimum: read.minimum,
      expiresOn: read.expiresOn,
      picture: read.picture,
      // The places can come later than the item.
      path: path.isEmpty ? known?.path ?? path : path,
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final items = [for (final id in widget.ids) ?_itemOf(id)];
    final isFull = widget.ids.length >= taskItemsLimit;
    return FocusPlace(
      node: _place,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        identifier: 'section.task-items',
        label: texts.screensEditorItems,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(child: ArcadeText(texts.screensEditorItems, style: context.type.fieldLabel)),
            const SizedBox(height: 6),
            RowFocus(
              rows: widget.ids,
              child: items.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: ArcadeSpace.s3),
                      child: RowList(
                        children: [
                          for (final item in items)
                            RowFocusRow(key: ValueKey(item.id), id: item.id, child: _row(context, item)),
                        ],
                      ),
                    ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                child: ArcadeButton(
                  id: 'items.choose',
                  label: texts.screensEditorItemsKey,
                  variant: ButtonVariant.secondary,
                  // Full, it is off but keeps the focus.
                  busy: widget.busy || isFull,
                  focusNode: widget.focusNode,
                  onPressed: () => unawaited(_choose()),
                ),
              ),
            ),
            NoteRegion(
              id: 'items.full',
              gap: 6,
              child: isFull ? Note(texts.screensEditorItemsFull, look: NoteLook.line) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, LocatedItem item) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final today = ref.watch(householdDayProvider) ?? widget.today;
    final low = isLow(quantity: item.quantity, minimum: item.minimum);
    final soon = expiresSoon(item.expiresOn, today: today);
    final url = '/things/items/${item.id}';
    return ArcadeRow(
      id: 'item.${item.id}',
      name: item.name,
      url: url,
      onOpen: () => openItem(context, url),
      tags: [
        if (low) Tag(texts.listsLow, tint: TagTint.role),
        if (soon) Tag(texts.listsExpiring, tint: TagTint.role),
      ],
      lines: [
        pathText(item.path.map((place) => place.name)),
        if (item.quantity case final quantity?)
          low
              ? texts.listsLowLine(quantity: format.number(quantity), minimum: format.number(item.minimum!))
              : texts.listsQuantity(quantity: format.number(quantity)),
        if (soon) expiryText(texts, format, item.expiresOn!, today: today),
      ],
      keys: [
        ArcadeButton(
          id: 'item.remove.${item.id}',
          label: texts.screensEditorItemsRemoveKey,
          semanticLabel: texts.screensEditorItemsRemoveName(name: item.name),
          size: ButtonSize.sm,
          tallTarget: true,
          busy: widget.busy,
          onPressed: () => _remove(item),
        ),
      ],
    );
  }
}
