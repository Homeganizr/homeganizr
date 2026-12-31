import 'dart:async';

import 'package:flutter/services.dart';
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
import 'delete_account_panel.dart';
import 'devices_panel.dart';
import 'email_panel.dart';
import 'language_panel.dart';
import 'notifications_panel.dart';
import 'password_panel.dart';
import 'profile_panel.dart';
import 'time_format_panel.dart';
import 'two_step_panel.dart';

/// Me: what belongs to the member alone, in numbered panels. It ends with who is signed in and "Sign out", which is the
/// only such key on a phone.
class MeScreen extends ConsumerStatefulWidget {
  const MeScreen({super.key, this.panel = ''});

  /// The panel that the address names after "#", or nothing.
  final String panel;

  @override
  ConsumerState<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends ConsumerState<MeScreen> {
  final _sections = <String, GlobalKey>{};

  /// Whose panels [_sections] names. A new session makes new panels.
  Object? _owner;

  /// The panel of the address is held in view while the lists above it arrive, until the person does something.
  bool _holds = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _showPanel();
  }

  @override
  void didUpdateWidget(MeScreen old) {
    super.didUpdateWidget(old);
    if (old.panel != widget.panel) _showPanel();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent _) {
    _holds = false;
    return false;
  }

  /// A turn after the frame: the heading of a new screen takes the focus first, and is scrolled to.
  void _showPanel() {
    _holds = widget.panel.isNotEmpty;
    _scrollToPanel();
  }

  void _scrollToPanel() {
    if (!_holds) return;
    Timer.run(() async {
      await WidgetsBinding.instance.endOfFrame;
      final section = mounted && _holds ? _sections[widget.panel]?.currentContext : null;
      if (section != null && section.mounted) await Scrollable.ensureVisible(section);
    });
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final session = ref.watch(sessionProvider);
    final reminders = ref.watch(reminderDeviceProvider);
    if (session is SignedIn && _owner != (session.me.member.id, session.epoch)) {
      _owner = (session.me.member.id, session.epoch);
      _sections.clear();
    }
    final panels = <(String, String, Widget Function(int number))>[
      ('profile', texts.profileTitle, (number) => ProfilePanel(number: number)),
      ('email', texts.emailTitle, (number) => EmailPanel(number: number)),
      ('password', texts.passwordTitle, (number) => PasswordPanel(number: number)),
      ('two-step', texts.twoStepTitle, (number) => TwoStepPanel(number: number)),
      ('language', texts.languageTitle, (number) => LanguagePanel(number: number)),
      ('time-format', texts.timeFormatTitle, (number) => TimeFormatPanel(number: number)),
      if (reminders != null)
        ('notifications', texts.remindersTitle, (number) => NotificationsPanel(number: number, device: reminders)),
      ('devices', texts.devicesTitle, (number) => DevicesPanel(number: number)),
      ('agents', texts.agentsTitle, (number) => AgentsPanel(number: number)),
      ('delete-account', texts.deleteAccountTitle, (number) => DeleteAccountPanel(number: number)),
    ];
    return ShellPage(
      child: _WhenItGrows(
        onGrown: _scrollToPanel,
        onTouched: () => _holds = false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShellHead(texts.screensMeTitle, eyebrow: texts.screensMeEyebrow, subLine: const _HouseLine()),
            if (session is SignedIn) ...[
              // What a panel holds never outlives its session.
              KeyedSubtree(
                key: ValueKey((session.me.member.id, session.epoch)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: ArcadeSpace.s5,
                  children: [
                    for (final (index, (id, title, build)) in panels.indexed)
                      KeyedSubtree(
                        key: _sections.putIfAbsent(id, GlobalKey.new),
                        child: PageSection(id: id, label: title, child: build(index + 1)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: ArcadeSpace.s6),
              _Foot(session.me.member.name),
            ],
          ],
        ),
      ),
    );
  }
}

/// Tells when [child] has another height, and when the person presses, drags or turns the wheel over it.
class _WhenItGrows extends StatelessWidget {
  const _WhenItGrows({required this.onGrown, required this.onTouched, required this.child});

  final VoidCallback onGrown;
  final VoidCallback onTouched;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => onTouched(),
    onPointerSignal: (_) => onTouched(),
    onPointerPanZoomStart: (_) => onTouched(),
    child: NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        onGrown();
        return true;
      },
      child: SizeChangedLayoutNotifier(child: child),
    ),
  );
}

/// "Your own account and settings. The household's are in House.", with a link to House.
class _HouseLine extends StatelessWidget {
  const _HouseLine();

  @override
  Widget build(BuildContext context) => ArcadeText.rich(
    TextSpan(
      children: richText(context.l10n.screensMeSub, {
        'house': (children) => TextLink.span(
          context,
          TextSpan(children: children).toPlainText(),
          id: 'me.house',
          url: '/house',
          onPressed: () => context.go('/house'),
        ),
      }),
    ),
    style: context.type.bodyDim,
  );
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
                children: richText(context.l10n.screensMeSignedIn(name: name), {
                  'b': (children) => TextSpan(style: type.bodyStrong, children: children),
                }),
              ),
              style: type.body,
            ),
            ArcadeButton(
              id: 'me.sign-out',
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
