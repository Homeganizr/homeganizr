import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/routing/placeholder.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
import '../household_creation.dart';
import 'create_form.dart';

/// "Set up your household": the form, and then "Check your inbox". Creation is closed on this server: sign-in.
class CreateHouseholdScreen extends ConsumerStatefulWidget {
  const CreateHouseholdScreen({super.key});

  @override
  ConsumerState<CreateHouseholdScreen> createState() => _CreateHouseholdScreenState();
}

class _CreateHouseholdScreenState extends ConsumerState<CreateHouseholdScreen> {
  bool _accepted = false;

  @override
  Widget build(BuildContext context) {
    final (asked, closed) = ref.watch(
      householdCreationStateProvider.select((a) => (a.data != null || a.failure != null, a.data?.open == false)),
    );
    // "Send a new link" makes a new form: nothing of the first one stays, and so no password.
    if (_accepted) return _CheckInbox(onRestart: () => setState(() => _accepted = false));
    if (!asked) return PlaceholderPage(context.l10n.sessionChecking);
    if (closed) return const _ToSignIn();
    return CreateForm(onAccepted: () => setState(() => _accepted = true));
  }
}

/// The same for a free email and for a taken one.
class _CheckInbox extends StatelessWidget {
  const _CheckInbox({required this.onRestart});

  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) => AuthLayout(
    id: 'inbox',
    title: context.l10n.screensConfirmationInboxTitle,
    intro: context.l10n.screensConfirmationInboxIntro,
    strongIntro: true,
    onBack: () => context.go('/signin'),
    children: [
      const SizedBox(height: 24),
      Padding(
        padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
        child: ArcadeButton(
          id: 'new-link',
          label: context.l10n.screensConfirmationNewLink,
          variant: ButtonVariant.primary,
          size: ButtonSize.lg,
          block: true,
          onPressed: onRestart,
        ),
      ),
    ],
  );
}

/// Opens sign-in in the place of this address: "Back" does not return to a closed screen.
class _ToSignIn extends StatefulWidget {
  const _ToSignIn();

  @override
  State<_ToSignIn> createState() => _ToSignInState();
}

class _ToSignInState extends State<_ToSignIn> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Router.neglect(context, () => context.go('/signin'));
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
