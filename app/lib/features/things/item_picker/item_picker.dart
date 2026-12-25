import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/place_tree.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language.dart';
import '../../../core/query/paged_query.dart';
import '../../../design/design.dart';
import '../find/search_answer.dart';
import '../items/items_queries.dart';
import '../pictures/thumb.dart';
import '../place_picker/place_browser.dart';

/// Opens the item choice in a tall sheet, at the place [start], or at Home when that place is not there. An item is found
/// by its name, or by going through the places. Answers the chosen item, or null when nothing was chosen. The focus goes
/// back to what opened it.
///
/// The items of [chosen] are shown as chosen and cannot be chosen again.
///
/// The answer holds what the choice showed: its name, its path and perhaps no quantity. For more, read `oneItemProvider`.
Future<LocatedItem?> showItemPicker(BuildContext context, {required String? start, required Set<String> chosen}) =>
    showArcadeDialog<LocatedItem>(
      context,
      builder: (context) => ArcadeDialog.sheet(
        id: 'picker',
        title: context.l10n.pickerItemTitle,
        sheet: _ItemPicker(start: start, chosen: chosen),
      ),
    );

class _ItemPicker extends StatelessWidget {
  const _ItemPicker({required this.start, required this.chosen});

  final String? start;
  final Set<String> chosen;

  @override
  Widget build(BuildContext context) {
    final cancel = ArcadeButton(
      id: 'picker.cancel',
      label: context.l10n.placesCancelKey,
      onPressed: () => closeSheet<LocatedItem>(context),
    );
    return PlaceBrowser(
      start: start,
      findLabel: context.l10n.findLabel,
      cancelKey: cancel,
      list: (context, level) => level.term.isEmpty
          // Another level starts at its top.
          ? _Level(key: ValueKey(level.here.id), level: level, chosen: chosen)
          : _Found(level: level, chosen: chosen),
      foot: (context, level) => BrowserFoot(maxHeight: level.height / 2, low: level.low, keys: [cancel]),
    );
  }
}

/// The places inside the one on show, then its items.
class _Level extends ConsumerStatefulWidget {
  const _Level({super.key, required this.level, required this.chosen});

  final BrowserLevel level;
  final Set<String> chosen;

  @override
  ConsumerState<_Level> createState() => _LevelState();
}

class _LevelState extends ConsumerState<_Level> {
  final _more = FocusNode(debugLabel: 'Show more');

  @override
  void dispose() {
    _more.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final level = widget.level;
    final BrowserLevel(:here, :chain) = level;
    final provider = placeItemsProvider(here.id);
    ref.listen(provider, (_, now) {
      // "Show more" goes with the last page.
      if (_more.hasFocus && !(now.data?.hasMore ?? false)) level.focusHere();
    });
    final answer = ref.watch(provider);
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    final inside = level.places.childrenOf(here.id);
    final path = [for (final place in chain) PathPlace(id: place.id, name: place.name)];
    final items = answer.data?.rows;
    return BrowserRows(
      low: level.low,
      count: inside.length + (items?.length ?? 0),
      row: (context, index) {
        if (index < inside.length) {
          final place = inside[index];
          return PlaceKeyRow(place, key: ValueKey(place.id), goesDown: true, onPressed: () => level.go(place));
        }
        final item = items![index - inside.length];
        return _ItemRow(
          LocatedItem(
            id: item.id,
            placeId: item.placeId,
            name: item.name,
            quantity: item.quantity,
            minimum: item.minimum,
            expiresOn: item.expiresOn,
            picture: item.picture,
            path: path,
          ),
          key: ValueKey(item.id),
          isChosen: widget.chosen.contains(item.id),
        );
      },
      after: [
        if (error != null && !answer.moreFailed)
          Note(
            error.words ?? texts.itemsLoadFailed,
            look: NoteLook.field,
            action: ArcadeButton(
              id: 'picker.items.retry',
              label: texts.itemsRetry,
              size: ButtonSize.sm,
              busy: error.retrying,
              onPressed: () => ref.read(provider.notifier).tryAgain(),
            ),
          )
        else if (items == null)
          LoadingLine(texts.itemsLoading, id: 'picker.items')
        else if (items.isEmpty)
          NoRows(texts.pickerNoItems(name: here.name)),
        if (answer.data?.hasMore ?? false)
          Align(
            alignment: Alignment.centerLeft,
            child: ArcadeButton(
              id: 'picker.more',
              label: texts.itemsShowMore,
              size: ButtonSize.sm,
              busy: answer.moreBusy,
              focusNode: _more,
              onPressed: () => ref.read(provider.notifier).more(),
            ),
          ),
        if (answer.moreFailed) Note(error?.words ?? texts.itemsMoreFailed, look: NoteLook.field),
      ],
    );
  }
}

/// What the search found, as on Things: an item is chosen, a place opens its level.
class _Found extends StatelessWidget {
  const _Found({required this.level, required this.chosen});

  final BrowserLevel level;
  final Set<String> chosen;

  @override
  Widget build(BuildContext context) {
    final edge = level.low ? ArcadeSpace.s2 : 14.0;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(14, edge, 18, edge),
      child: FocusTraversalGroup(
        child: SearchAnswer(
          term: searchTerm(level.term),
          rows: (results) => RowList(children: [for (final result in results) ?_row(result)]),
          none: NoRows(context.l10n.findEmptyTitle),
        ),
      ),
    );
  }

  Widget? _row(SearchResult result) {
    final key = ValueKey((result.kind.toJson(), result.id));
    if (result.kind == SearchResultKind.item && result.path.isNotEmpty) {
      return _ItemRow(
        LocatedItem(
          id: result.id,
          placeId: result.path.last.id,
          name: result.name,
          picture: result.picture,
          path: result.path,
        ),
        key: key,
        isChosen: chosen.contains(result.id),
      );
    }
    final place = result.kind == SearchResultKind.place ? level.places.find(result.id) : null;
    if (place == null) return null;
    return PlaceKeyRow(
      place,
      key: key,
      sub: pathText(result.path.map((step) => step.name)),
      goesDown: true,
      onPressed: () => level.go(place),
    );
  }
}

/// An item to choose. Two items can have one name, so its path stands under it.
class _ItemRow extends StatelessWidget {
  const _ItemRow(this.item, {super.key, required this.isChosen});

  final LocatedItem item;
  final bool isChosen;

  @override
  Widget build(BuildContext context) {
    final chosen = context.l10n.pickerItemChosen;
    final path = pathText(item.path.map((place) => place.name));
    return BrowserKey(
      id: 'picker.item.${item.id}',
      label: [item.name, path, if (isChosen) chosen].join(', '),
      onPressed: isChosen ? null : () => closeSheet(context, item),
      builder: (color) => Row(
        spacing: ArcadeSpace.s3,
        children: [
          Thumb(picture: item.picture),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: ArcadeSpace.s1,
              children: [
                KeyWords(item.name, sub: path, color: color),
                if (isChosen) Tag(chosen),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
