import 'dart:async';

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
    void toThings() => context.go('/things');
    if (!_deleting && (_gone || notFound)) {
      return ShellPage(menuOnPhone: false, onBack: toThings, child: const _Gone());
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
    final stored = read?.copyWith(
      quantity: shownQuantity(counts, read.id, read.quantity, readNumber: item!.readNumber),
    );
    if (tree != null && home != null && (itemId == null || stored != null)) {
      return ItemForm(
        stored: stored,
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
      onBack: toThings,
      child: problem == null ? LoadingLine(texts.itemLoading, id: 'item') : EmptyState(problem, action: tryAgain),
    );
  }
}

/// The item was deleted, or it never was in this household.
class _Gone extends StatefulWidget {
  const _Gone();

  @override
  State<_Gone> createState() => _GoneState();
}

class _GoneState extends State<_Gone> {
  static const _things = '/things';
  final _key = FocusNode(debugLabel: 'back to Things');

  @override
  void initState() {
    super.initState();
    // After the focus of the form that went away has moved.
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(_takeFocus));
  }

  /// Not from a control of the menu that somebody is using.
  void _takeFocus() {
    final focused = FocusManager.instance.primaryFocus;
    if (mounted && (focused == null || focused.skipTraversal || focused is FocusScopeNode)) _key.requestFocus();
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ScreenHeading(
        title: context.l10n.itemGone,
        child: Heading(context.l10n.itemGone, look: HeadingLook.h1, id: 'page'),
      ),
      const SizedBox(height: ArcadeSpace.s4),
      ArcadeButton.link(
        id: 'item.gone',
        label: context.l10n.itemGoneAction,
        variant: ButtonVariant.primary,
        size: ButtonSize.sm,
        focusNode: _key,
        url: _things,
        onPressed: () => context.go(_things),
      ),
    ],
  );
}
