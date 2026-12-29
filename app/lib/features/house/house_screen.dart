import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'household_panel.dart';
import 'members_panel.dart';

/// House: who lives here and how the house works, in numbered panels. What belongs to the member alone is on Me.
class HouseScreen extends ConsumerWidget {
  const HouseScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final session = ref.watch(sessionProvider);
    return ShellPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellHead(texts.screensHouseTitle, eyebrow: texts.screensHouseEyebrow, subLine: const _WhereLine()),
          if (session is SignedIn) ...[
            // What a panel holds never outlives its session.
            KeyedSubtree(
              key: ValueKey((session.me.member.id, session.epoch)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: ArcadeSpace.s5,
                children: [
                  PageSection(id: 'members', label: texts.membersTitle, child: const MembersPanel(number: 1)),
                  PageSection(id: 'household', label: texts.householdTitle, child: const HouseholdPanel(number: 2)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Who lives here and how the house works. …", with a link to Things, then where the member's own settings are, with
/// a link to Me. A text holds one link.
class _WhereLine extends StatelessWidget {
  const _WhereLine();

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    // One group: beside "Add task" the keyboard would take the two lines as one row, and the lower link first.
    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (screen, sentence) in [('things', texts.screensHouseSub), ('me', texts.screensHouseOwn)])
            ArcadeText.rich(
              TextSpan(
                children: richText(sentence, {
                  screen: (children) => TextLink.span(
                    context,
                    TextSpan(children: children).toPlainText(),
                    id: 'house.$screen',
                    url: '/$screen',
                    onPressed: () => context.go('/$screen'),
                  ),
                }),
              ),
              style: context.type.bodyDim,
            ),
        ],
      ),
    );
  }
}
