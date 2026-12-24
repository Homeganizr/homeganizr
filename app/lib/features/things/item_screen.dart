import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/api/server_message.dart';
import '../../core/household/places.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/query/query.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'item_form.dart';
import 'items/items_queries.dart';

/// Adding an item, or editing, moving and deleting one.
class ItemScreen extends StatelessWidget {
  const ItemScreen({super.key, this.itemId, this.placeId});

  /// Null for a new item.
  final String? itemId;

  /// Where a new item goes until the member chooses another place. Home when null.
  final String? placeId;

  @override
  Widget build(BuildContext context) =>
      // Each item is a page of its own: nothing typed for one may stay for the next.
      _ItemPage(key: ValueKey(itemId), itemId: itemId, placeId: placeId);
}

class _ItemPage extends ConsumerWidget {
  const _ItemPage({super.key, required this.itemId, required this.placeId});

  final String? itemId;
  final String? placeId;

  static bool _isGone(Object? failure) => failure is ServerMessage && failure.status == 404;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final places = ref.watch(householdPlacesProvider);
    final itemId = this.itemId;
    final item = itemId == null ? null : ref.watch(oneItemProvider(itemId));
    if (_isGone(item?.failure)) return const ShellPage(menuOnPhone: false, child: _Gone());

    final language = ref.watch(currentLanguageProvider);
    final error = switch (item) {
      final item? => errorView(item, language) ?? errorView(places, language),
      null => errorView(places, language),
    };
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
    final stored = item?.data;
    final ready = tree != null && home != null && (itemId == null || stored != null);
    final path = tree?.pathTo(stored?.placeId ?? placeId ?? home?.id ?? '') ?? const <Place>[];
    final back = '/things/${path.lastOrNull?.id ?? home?.id}';

    return ShellPage(
      menuOnPhone: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ready)
            Padding(
              key: const ValueKey('back'),
              padding: const EdgeInsets.only(bottom: 18),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ArcadeButton.link(
                  id: 'item.back',
                  label: '◄ ${texts.itemBack}',
                  semanticLabel: texts.itemBack,
                  size: ButtonSize.sm,
                  url: back,
                  onPressed: () => context.go(back),
                ),
              ),
            ),
          ShellHead(
            itemId == null ? texts.itemNewTitle : texts.itemEditTitle,
            key: const ValueKey('head'),
            eyebrow: texts.itemEyebrow,
            look: HeadingLook.h1,
            showAdd: false,
          ),
          // A later read failed: the form stays, and the reason stands above it.
          NoteRegion(
            key: const ValueKey('note'),
            id: 'item.load',
            child: problem == null || !ready
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
                    child: Note(problem, look: NoteLook.field, action: tryAgain),
                  ),
          ),
          if (ready)
            ItemForm(stored: stored, path: path, back: back)
          else if (problem != null)
            EmptyState(problem, action: tryAgain)
          else
            LoadingLine(texts.itemLoading, id: 'item'),
        ],
      ),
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
