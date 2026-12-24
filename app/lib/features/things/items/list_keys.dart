import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';

/// The two lists of the whole home. They are one page; the address says which one is open.
enum ListTab {
  expiring('/things/lists'),
  low('/things/lists?tab=low');

  const ListTab(this.url);

  final String url;

  static ListTab of(Uri address) => address.queryParameters['tab'] == 'low' ? low : expiring;
}

/// The two keys to the lists: on Things, and as tabs on the page of the lists, where [current] is held down.
class ListKeys extends StatelessWidget {
  const ListKeys({super.key, this.current, this.currentFocus});

  final ListTab? current;

  /// The focus of the key of [current].
  final FocusNode? currentFocus;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.lists',
      role: SemanticsRole.navigation,
      label: texts.listsLabel,
      child: Padding(
        padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeSpace.s5 + ArcadeDepth.md),
        child: FlexWrap(
          columnGap: ArcadeSpace.s3,
          rowGap: ArcadeSpace.s3,
          align: CrossAxisAlignment.stretch,
          children: [
            for (final tab in ListTab.values)
              FlexItem(
                basis: 140,
                grow: true,
                maxWidth: 250,
                child: ArcadeButton.link(
                  id: 'lists.${tab.name}',
                  label: switch (tab) {
                    ListTab.expiring => texts.listsExpiring,
                    ListTab.low => texts.listsLow,
                  },
                  url: tab.url,
                  variant: ButtonVariant.secondary,
                  block: true,
                  current: tab == current,
                  focusNode: tab == current ? currentFocus : null,
                  onPressed: () => context.go(tab.url),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
