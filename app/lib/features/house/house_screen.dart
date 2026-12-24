import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import '../../shell/sign_out.dart';
import 'agents_panel.dart';
import 'devices_panel.dart';
import 'household_panel.dart';
import 'language_panel.dart';
import 'members_panel.dart';
import 'time_format_panel.dart';

/// House: who lives here and how the house works, in numbered panels. It ends with who is signed in and "Sign out",
/// which is the only such key on a phone.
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
          ShellHead(texts.screensHouseTitle, eyebrow: texts.screensHouseEyebrow, subLine: const _ThingsLine()),
          if (session is SignedIn) ...[
            // What a panel holds never outlives its session.
            KeyedSubtree(
              key: ValueKey((session.me.member.id, session.epoch)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: ArcadeSpace.s5,
                children: [
                  _Part('members', texts.membersTitle, const MembersPanel(number: 1)),
                  _Part('household', texts.householdTitle, const HouseholdPanel(number: 2)),
                  _Part('language', texts.languageTitle, const LanguagePanel(number: 3)),
                  _Part('time-format', texts.timeFormatTitle, const TimeFormatPanel(number: 4)),
                  _Part('agents', texts.agentsTitle, const AgentsPanel(number: 5)),
                  _Part('devices', texts.devicesTitle, const DevicesPanel(number: 6)),
                ],
              ),
            ),
            const SizedBox(height: ArcadeSpace.s6),
            _Foot(session.me.member.name),
          ],
        ],
      ),
    );
  }
}

/// A panel as a region of the page, for a screen reader and for tests: `section.<id>`.
class _Part extends StatelessWidget {
  const _Part(this.id, this.title, this.panel);

  final String id;
  final String title;
  final Widget panel;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    identifier: 'section.$id',
    role: SemanticsRole.region,
    label: title,
    child: panel,
  );
}

/// "Who lives here and how the house works. Rooms are in Things.", with a link to Things.
class _ThingsLine extends StatelessWidget {
  const _ThingsLine();

  @override
  Widget build(BuildContext context) {
    final style = context.type.bodyDim;
    final lit = context.colors.stateLit;
    return ArcadeText.rich(
      TextSpan(
        children: richText(context.l10n.screensHouseSub, {
          'things': (children) {
            final word = TextSpan(children: children).toPlainText();
            return WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: Pressable(
                onPressed: () => context.go('/things'),
                keys: PressKeys.link,
                semantics: (onTap) => SemanticsProperties(
                  identifier: 'link.house.things',
                  label: word,
                  link: true,
                  linkUrl: Uri.parse('/things'),
                  onTap: onTap,
                ),
                builder: (context, state) => LinkRing(
                  focused: state.focused,
                  child: ArcadeText(
                    word,
                    style: style.copyWith(color: lit),
                    rule: TextRule(lit, fromBaseline: 0.12, width: 1),
                  ),
                ),
              ),
            );
          },
        }),
      ),
      style: style,
    );
  }
}

/// Who is signed in, and the way out.
class _Foot extends ConsumerWidget {
  const _Foot(this.name);

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final type = context.type;
    return Face(
      look: FaceLook(face: colors.none, edge: colors.borderLine, dashed: true, radius: ArcadeRadius.md),
      padding: const EdgeInsets.all(ArcadeSpace.s4),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: ArcadeSpace.s3,
          runSpacing: ArcadeSpace.s3,
          children: [
            ArcadeText.rich(
              TextSpan(
                children: richText(context.l10n.screensHouseSignedIn(name: name), {
                  'b': (children) => TextSpan(style: type.bodyStrong, children: children),
                }),
              ),
              style: type.body,
            ),
            ArcadeButton(
              id: 'house.sign-out',
              label: context.l10n.shellSignOut,
              size: ButtonSize.sm,
              busy: ref.watch(signOutProvider) == SignOutState.leaving,
              onPressed: () => unawaited(ref.read(signOutProvider.notifier).press()),
            ),
          ],
        ),
      ),
    );
  }
}
