import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/server_message.dart';
import '../../core/household/places.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'gone.dart';
import 'item_form.dart';
import 'items/counting.dart';
import 'items/items_queries.dart';

/// Adding an item, or editing, moving and deleting one.
class ItemScreen extends ConsumerStatefulWidget {
  const ItemScreen({super.key, this.itemId, this.placeId});

  /// Null for a new item.
  final String? itemId;

  /// Where a new item goes until the member chooses another place. Home when null.
  final String? placeId;

  @override
  ConsumerState<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends ConsumerState<ItemScreen> {
  /// This member's own delete is on its way: a read that finds nothing does not take the screen away.
  bool _deleting = false;

  /// A write was answered "not found". It is said at once, before a read says so too.
  bool _gone = false;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final places = ref.watch(householdPlacesProvider);
    final itemId = widget.itemId;
    final item = itemId == null ? null : ref.watch(oneItemProvider(itemId));
    final notFound = switch (item?.failure) {
      ServerMessage(status: 404) => true,
      _ => false,
    };
    final left = LeftEditor.of(GoRouterState.of(context));
    void back() => left == null ? context.go('/things') : context.go(left.address, extra: left.toExtra());
    if (!_deleting && (_gone || notFound)) {
      return ShellPage(
        menuOnPhone: false,
        onBack: back,
        child: Gone(id: 'item.gone', title: texts.itemGone, action: texts.itemGoneAction),
      );
    }

    final language = ref.watch(currentLanguageProvider);
    final error = (item == null || notFound ? null : errorView(item, language)) ?? errorView(places, language);
    final problem = error == null ? null : error.words ?? texts.itemLoadFailed;
    final tryAgain = ArcadeButton(
      id: 'item.retry',
      label: texts.itemsRetry,
      size: ButtonSize.sm,
      busy: error?.retrying ?? false,
      onPressed: () {
        if (places.failure != null) ref.read(householdPlacesProvider.notifier).tryAgain();
        if (itemId != null && item?.failure != null) ref.read(oneItemProvider(itemId).notifier).tryAgain();
      },
    );

    final tree = places.data;
    final home = tree?.home;
    final read = item?.data;
    // A count that is still on its way shows in the field as it does on the row.
    final counts = ref.watch(itemCountsProvider);
    final stored = read?.item.copyWith(
      quantity: shownQuantity(counts, read.id, read.quantity, readNumber: item!.readNumber),
    );
    if (tree != null && home != null && (itemId == null || stored != null)) {
      return ItemForm(
        stored: stored,
        tasks: read?.tasks ?? const [],
        moreTasks: read?.moreTasks ?? false,
        places: tree,
        home: home,
        placeId: widget.placeId,
        // A later read failed: the form stays, and the reason stands above it.
        note: problem == null ? null : Note(problem, look: NoteLook.field, action: tryAgain),
        onDeleting: (deleting) => mounted ? setState(() => _deleting = deleting) : null,
        onGone: () => mounted ? setState(() => _gone = true) : null,
      );
    }
    // No heading yet: the focus goes to the one of the form when it comes.
    return ShellPage(
      menuOnPhone: false,
      onBack: back,
      child: problem == null ? LoadingLine(texts.itemLoading, id: 'item') : EmptyState(problem, action: tryAgain),
    );
  }
}
