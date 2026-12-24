import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/device/device.dart';
import '../../../core/format/format.dart';
import '../../../core/household/today.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/l10n/language.dart';
import '../../../core/query/paged_query.dart';
import '../../../design/design.dart';
import 'count_note.dart';
import 'counting.dart';
import 'expiry.dart';
import 'item_tile.dart';
import 'items_queries.dart';
import 'quantity_keys.dart';
import 'row_focus.dart';

/// The items kept in one place, by name.
class ItemsSection extends ConsumerStatefulWidget {
  const ItemsSection({
    super.key,
    required this.placeId,
    required this.title,
    this.note,
    required this.emptyTitle,
    required this.emptyText,
    this.mark,
    this.addOnPhoneOnly = false,
  });

  final String placeId;
  final String title;
  final String? note;
  final String emptyTitle;
  final String emptyText;

  /// The item to mark: the one that a search result or a save led to.
  final String? mark;

  /// On the computer, the "Add item" key is in the head of the page.
  final bool addOnPhoneOnly;

  @override
  ConsumerState<ItemsSection> createState() => _ItemsSectionState();
}

class _ItemsSectionState extends ConsumerState<ItemsSection> {
  final _add = FocusNode(debugLabel: 'Add item');
  final _more = FocusNode(debugLabel: 'Show more');
  final _rows = GlobalKey<RowFocusState>();

  /// The marked item that was brought into view, once.
  String? _shown;

  PlaceItems get _items => ref.read(placeItemsProvider(widget.placeId).notifier);

  @override
  void initState() {
    super.initState();
    _items.lookFor(widget.mark);
    _showMarked();
  }

  @override
  void didUpdateWidget(ItemsSection old) {
    super.didUpdateWidget(old);
    if (old.mark == widget.mark && old.placeId == widget.placeId) return;
    _items.lookFor(widget.mark);
    _showMarked();
  }

  @override
  void dispose() {
    _more.dispose();
    _add.dispose();
    super.dispose();
  }

  void _onAnswer(Answer<Pages<ItemRow>>? before, Answer<Pages<ItemRow>> now) {
    if (identical(before?.data, now.data)) return;
    if (_more.hasFocus && !(now.data?.hasMore ?? false)) _focusFirstNew(before, now);
    // A read that started before the mark was known may stop short of it.
    _items.lookFor(widget.mark);
    _showMarked();
  }

  /// "Show more" goes with the last page. The focus moves to the first of what came.
  void _focusFirstNew(Answer<Pages<ItemRow>>? before, Answer<Pages<ItemRow>> now) {
    final known = {for (final row in before?.data?.rows ?? const <ItemRow>[]) row.id};
    final first = now.data?.rows.where((row) => !known.contains(row.id)).firstOrNull;
    // After the key that went away has handed the focus to the page.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() => _rows.currentState?.focusRow(first?.id)),
    );
  }

  /// Brings the marked item to the middle of the window and gives it the focus.
  void _showMarked() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final mark = widget.mark;
    if (!mounted || mark == null || mark == _shown) return;
    final row = _rows.currentState?.contextOf(mark);
    if (row == null) return;
    _shown = mark;
    _rows.currentState?.focusRow(mark);
    unawaited(Scrollable.ensureVisible(row, alignment: 0.5));
  });

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final provider = placeItemsProvider(widget.placeId);
    ref.listen(provider, _onAnswer);
    final answer = ref.watch(provider);
    final list = answer.data;
    final error = errorView(answer, ref.watch(currentLanguageProvider));
    // What "Show more" could not read is said beside its key.
    final problem = error == null || answer.moreFailed ? null : error.words ?? texts.itemsLoadFailed;
    final tryAgain = ArcadeButton(
      id: 'items.retry',
      label: texts.itemsRetry,
      size: ButtonSize.sm,
      busy: answer.reading,
      onPressed: () => _items.tryAgain(),
    );
    final addUrl = '/things/items/new?place=${widget.placeId}';

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.items',
      role: SemanticsRole.region,
      label: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(widget.title, id: 'items', note: widget.note),
          NoteRegion(
            id: 'items',
            child: problem == null || list == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                    child: Note(problem, look: NoteLook.field, action: tryAgain),
                  ),
          ),
          if (list == null)
            problem == null
                ? LoadingLine(texts.itemsLoading, id: 'items')
                : EmptyState(problem, icon: ArcadeIcons.things, action: tryAgain)
          else
            RowFocus(
              key: _rows,
              rows: [for (final item in list.rows) item.id],
              onNone: () {
                if (_add.context != null) _add.requestFocus();
              },
              child: list.rows.isEmpty
                  ? EmptyState(widget.emptyTitle, text: widget.emptyText, icon: ArcadeIcons.things)
                  : RowList(
                      children: [
                        for (final item in list.rows)
                          RowFocusRow(
                            key: ValueKey(item.id),
                            id: item.id,
                            child: _ItemRow(item, readNumber: answer.readNumber, marked: item.id == widget.mark),
                          ),
                      ],
                    ),
            ),
          if (list != null && list.hasMore)
            Padding(
              padding: const EdgeInsets.only(top: 14, right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ArcadeButton(
                  id: 'items.more',
                  label: texts.itemsShowMore,
                  size: ButtonSize.sm,
                  busy: answer.moreBusy,
                  focusNode: _more,
                  onPressed: () => _items.more(),
                ),
              ),
            ),
          NoteRegion(
            id: 'items.more',
            gap: ArcadeSpace.s3,
            child: answer.moreFailed ? Note(error?.words ?? texts.itemsMoreFailed, look: NoteLook.field) : null,
          ),
          CountNote(key: ValueKey(widget.placeId)),
          if (list != null && !(widget.addOnPhoneOnly && context.isComputer))
            Padding(
              padding: const EdgeInsets.only(top: 14, right: ArcadeDepth.md, bottom: ArcadeDepth.md),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ArcadeButton.link(
                  id: 'items.add',
                  label: texts.itemsAddKey,
                  variant: ButtonVariant.primary,
                  url: addUrl,
                  focusNode: _add,
                  onPressed: () => context.go(addUrl),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ItemRow extends ConsumerWidget {
  const _ItemRow(this.item, {required this.readNumber, required this.marked});

  final ItemRow item;

  /// The read that brought it.
  final int readNumber;
  final bool marked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    // The list does not say which day it is. On a device that does not know the time zone, its own day has to do.
    final today = ref.watch(householdDayProvider) ?? dayOnDevice(ref.watch(deviceTimeProvider).now());
    final details = [
      if (item.expiresOn case final day?) expiryText(texts, format, day, today: today),
      if (item.minimum case final minimum?) texts.itemsKeepAtLeast(quantity: format.number(minimum)),
    ];
    return ItemTile(
      id: item.id,
      name: item.name,
      url: '/things/items/${item.id}',
      picture: item.picture,
      lines: [if (details.isNotEmpty) details.join(' · ')],
      marked: marked ? texts.itemsMarked : null,
      count: switch (shownQuantity(ref.watch(itemCountsProvider), item.id, item.quantity, readNumber: readNumber)) {
        final quantity? => QuantityKeys(itemId: item.id, name: item.name, quantity: quantity),
        null => null,
      },
    );
  }
}
