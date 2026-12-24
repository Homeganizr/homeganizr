import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/device/device.dart';
import '../../core/format/format.dart';
import '../../core/household/place_tree.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'items/count_note.dart';
import 'items/counting.dart';
import 'items/expiry.dart';
import 'items/item_tile.dart';
import 'items/items_queries.dart';
import 'items/list_keys.dart';
import 'items/quantity_keys.dart';
import 'items/row_focus.dart';
import 'say.dart';

/// What expires soon and what is running low, anywhere in the home. One page with two tabs.
class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key, required this.tab});

  final ListTab tab;

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen> {
  final _currentTab = FocusNode(debugLabel: 'the tab that is open');

  @override
  void dispose() {
    _currentTab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final (title, sub) = switch (widget.tab) {
      ListTab.expiring => (texts.listsExpiring, texts.listsExpiringSub),
      ListTab.low => (texts.listsLow, texts.listsLowSub),
    };
    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ArcadeButton.link(
                id: 'back',
                label: texts.shellNavThings,
                icon: ArcadeIcons.back,
                size: ButtonSize.sm,
                url: '/things',
                onPressed: () => context.go('/things'),
              ),
            ),
          ),
          ShellHead(title, eyebrow: texts.listsEyebrow, sub: sub, look: HeadingLook.h1, showAdd: false),
          ListKeys(current: widget.tab, currentFocus: _currentTab),
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: switch (widget.tab) {
                ListTab.expiring => _Expiring(title: title, fallback: _currentTab),
                ListTab.low => _Low(title: title, fallback: _currentTab),
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Expiring extends ConsumerWidget {
  const _Expiring({required this.title, required this.fallback});

  final String title;
  final FocusNode fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final answer = ref.watch(itemsExpiringProvider);
    final list = answer.data;
    return _HomeList(
      title: title,
      answer: answer,
      items: list?.items,
      more: list?.more ?? false,
      isReading: () => ref.read(itemsExpiringProvider).reading,
      onTryAgain: () => ref.read(itemsExpiringProvider.notifier).tryAgain(),
      emptyTitle: texts.listsExpiringEmptyTitle,
      emptyText: texts.listsExpiringEmptyText,
      fallback: fallback,
      row: (item, resting) => ItemTile(
        id: item.id,
        name: item.name,
        url: _urlOf(item),
        picture: item.picture,
        strong: switch (item.expiresOn) {
          final day? => expiryText(texts, format, day, today: list!.today),
          null => null,
        },
        lines: [
          if (item.quantity case final quantity?) texts.listsQuantity(quantity: format.number(quantity)),
          pathText(item.path.map((place) => place.name)),
        ],
      ),
    );
  }
}

class _Low extends ConsumerWidget {
  const _Low({required this.title, required this.fallback});

  final String title;
  final FocusNode fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final format = ref.watch(formatProvider);
    final answer = ref.watch(itemsLowProvider);
    final counts = ref.watch(itemCountsProvider);
    return _HomeList(
      title: title,
      answer: answer,
      items: answer.data?.items,
      more: answer.data?.more ?? false,
      isReading: () => ref.read(itemsLowProvider).reading,
      onTryAgain: () => ref.read(itemsLowProvider.notifier).tryAgain(),
      emptyTitle: texts.listsLowEmptyTitle,
      emptyText: texts.listsLowEmptyText,
      fallback: fallback,
      counted: true,
      row: (item, resting) {
        final quantity = shownQuantity(counts, item.id, item.quantity, readNumber: answer.readNumber) ?? 0;
        return ItemTile(
          id: item.id,
          name: item.name,
          url: _urlOf(item),
          picture: item.picture,
          strong: texts.listsLowLine(quantity: format.number(quantity), minimum: format.number(item.minimum ?? 0)),
          lines: [pathText(item.path.map((place) => place.name))],
          count: QuantityKeys(itemId: item.id, name: item.name, quantity: quantity, ignore: resting),
        );
      },
    );
  }
}

/// The name opens the place, with the item marked there.
String _urlOf(LocatedItem item) => '/things/${item.placeId}?mark=${item.id}';

/// The rows and the states that both lists share.
class _HomeList extends ConsumerStatefulWidget {
  const _HomeList({
    required this.title,
    required this.answer,
    required this.items,
    required this.more,
    required this.isReading,
    required this.onTryAgain,
    required this.emptyTitle,
    required this.emptyText,
    required this.fallback,
    required this.row,
    this.counted = false,
  });

  final String title;
  final Answer<Object> answer;
  final List<LocatedItem>? items;

  /// The home holds more than the server gives.
  final bool more;

  /// Whether a read is on its way at this moment, before the next frame shows it.
  final bool Function() isReading;
  final VoidCallback onTryAgain;
  final String emptyTitle;
  final String emptyText;

  /// Takes the focus when the last row leaves.
  final FocusNode fallback;

  /// `resting` answers whether the keys of the rows are to ignore presses just now.
  final Widget Function(LocatedItem item, bool Function() resting) row;

  /// The rows have count keys, so a press can make one leave. A screen reader is told of each that leaves while the list
  /// is on screen.
  final bool counted;

  @override
  ConsumerState<_HomeList> createState() => _HomeListState();
}

class _HomeListState extends ConsumerState<_HomeList> {
  /// A second tap just after a row left would hit the row that moved up.
  static const _rest = Duration(milliseconds: 600);

  /// When a row left.
  Duration? _leftAt;

  /// The list was read while it was on screen. What an older one lost meanwhile is not news.
  bool _fresh = false;

  @override
  void initState() {
    super.initState();
    // By then the query has started to read again, if what it kept is out of date.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => scheduleMicrotask(() {
        if (mounted && widget.items != null && !widget.isReading()) _fresh = true;
      }),
    );
  }

  bool _isResting() {
    final leftAt = _leftAt;
    return leftAt != null && ref.read(deviceTimeProvider).elapsed() - leftAt < _rest;
  }

  @override
  void didUpdateWidget(_HomeList old) {
    super.didUpdateWidget(old);
    final (before, now) = (old.items, widget.items);
    if (identical(before, now)) return;
    if (before != null && now != null) {
      final ids = [for (final item in now) item.id];
      final gone = before.where((item) => !ids.contains(item.id));
      if (gone.isNotEmpty) _leftAt = ref.read(deviceTimeProvider).elapsed();
      if (widget.counted && _fresh && gone.isNotEmpty) {
        final words = [for (final item in gone) context.l10n.listsLeft(name: item.name)].join(' ');
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? say(context, words) : null);
      }
    }
    if (now != null) _fresh = true;
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final items = widget.items;
    final error = errorView(widget.answer, ref.watch(currentLanguageProvider));
    final problem = error == null ? null : error.words ?? texts.itemsLoadFailed;
    final tryAgain = ArcadeButton(
      id: 'list.retry',
      label: texts.itemsRetry,
      size: ButtonSize.sm,
      busy: widget.answer.reading,
      onPressed: widget.onTryAgain,
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.list',
      role: SemanticsRole.region,
      label: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoteRegion(
            id: 'list',
            child: problem == null || items == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                    child: Note(problem, look: NoteLook.field, action: tryAgain),
                  ),
          ),
          if (items == null)
            problem == null
                ? LoadingLine(texts.itemsLoading, id: 'list')
                : EmptyState(problem, icon: ArcadeIcons.things, action: tryAgain)
          else
            RowFocus(
              rows: [for (final item in items) item.id],
              onNone: widget.fallback.requestFocus,
              toFirst: true,
              child: items.isEmpty
                  ? EmptyState(widget.emptyTitle, text: widget.emptyText, icon: ArcadeIcons.things)
                  : RowList(
                      children: [
                        for (final item in items)
                          RowFocusRow(key: ValueKey(item.id), id: item.id, child: widget.row(item, _isResting)),
                      ],
                    ),
            ),
          NoteRegion(
            id: 'list.more',
            gap: ArcadeSpace.s3,
            child: widget.more ? Note(texts.listsMore, look: NoteLook.field) : null,
          ),
          if (widget.counted) const CountNote(),
        ],
      ),
    );
  }
}
