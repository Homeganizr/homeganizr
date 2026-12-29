import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/reminders/reminders.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import '../../shell/sign_out.dart';
import 'agents_panel.dart';
import 'devices_panel.dart';
import 'household_panel.dart';
import 'language_panel.dart';
import 'members_panel.dart';
import 'notifications_panel.dart';
import 'time_format_panel.dart';

/// House: who lives here and how the house works, in numbered panels. It ends with who is signed in and "Sign out",
/// which is the only such key on a phone.
class HouseScreen extends ConsumerWidget {
  const HouseScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final session = ref.watch(sessionProvider);
    final reminders = ref.watch(reminderDeviceProvider);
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
                  PageSection(id: 'members', label: texts.membersTitle, child: const MembersPanel(number: 1)),
                  PageSection(id: 'household', label: texts.householdTitle, child: const HouseholdPanel(number: 2)),
                  PageSection(id: 'language', label: texts.languageTitle, child: const LanguagePanel(number: 3)),
                  PageSection(id: 'time-format', label: texts.timeFormatTitle, child: const TimeFormatPanel(number: 4)),
                  PageSection(id: 'agents', label: texts.agentsTitle, child: const AgentsPanel(number: 5)),
                  PageSection(id: 'devices', label: texts.devicesTitle, child: const DevicesPanel(number: 6)),
                  if (reminders != null)
                    PageSection(
                      id: 'notifications',
                      label: texts.remindersTitle,
                      child: NotificationsPanel(number: 7, device: reminders),
                    ),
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

/// "Who lives here and how the house works. Rooms are in Things.", with a link to Things.
class _ThingsLine extends StatelessWidget {
  const _ThingsLine();

  @override
  Widget build(BuildContext context) {
    return ArcadeText.rich(
      TextSpan(
        children: richText(context.l10n.screensHouseSub, {
          'things': (children) => TextLink.span(
            context,
            TextSpan(children: children).toPlainText(),
            id: 'house.things',
            url: '/things',
            onPressed: () => context.go('/things'),
          ),
        }),
      ),
      style: context.type.bodyDim,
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
