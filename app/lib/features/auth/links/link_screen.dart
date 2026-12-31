import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/routing/gates.dart';
import '../../../core/server/server_health.dart';
import '../../../core/server/server_origin.dart';
import '../../../core/session/session.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
import '../leave_at_once.dart';
import '../second_step_screen.dart';
import 'email_links.dart';
import 'link_form.dart';
import 'link_page.dart';

/// The screen that a link in an email opens: the form, the notice for a browser that is signed in already, or the plain
/// screen for a link that cannot be used.
class LinkScreen extends ConsumerStatefulWidget {
  const LinkScreen(this.page, {super.key});

  final LinkPage page;

  @override
  ConsumerState<LinkScreen> createState() => _LinkScreenState();
}

class _LinkScreenState extends ConsumerState<LinkScreen> {
  /// A request of the form is on its way. The form then stays, also when the app finds meanwhile that somebody is signed
  /// in: the answer says what happened.
  bool _working = false;

  /// The second step, after a new password: the link that led to it, and its proof. The proof is in memory here alone.
  ({String entry, String proof})? _step;

  /// Why the second step of this link is over, in the server's words.
  ({String entry, String words})? _over;

  void _onSecondStep(String entry, String proof) {
    if (mounted) setState(() => _step = (entry: entry, proof: proof));
  }

  void _onOver(String entry, String words) => setState(() {
    _step = null;
    _over = (entry: entry, words: words);
  });

  void _onWorking(bool working) {
    if (mounted) setState(() => _working = working);
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final links = ref.watch(emailLinksProvider);
    // The proof is for the server that gave it.
    ref.listen(serverOriginProvider, (_, _) => setState(() => _step = _over = null));
    final (known, signedIn) = ref.watch(sessionProvider.select((s) => (s is! SessionUnknown, s is SignedIn)));
    if (!known) return const SessionGate(member: false, child: SizedBox.shrink());
    return ListenableBuilder(
      listenable: links,
      builder: (context, _) {
        final entry = links.entryAt(page.path);
        if (_step case (entry: final of, :final proof) when of == entry) {
          // The step is done, or another tab signed in.
          if (signedIn && !_working) return LeaveAtOnce((context) => openNow(GoRouter.of(context)));
          return SecondStepScreen(
            proof: proof,
            compact: true,
            intro: context.l10n.twoStepSignInSaved,
            onBack: () => context.go('/signin'),
            onOver: (words) => _onOver(of, words),
            onWorking: _onWorking,
          );
        }
        if (_over case (entry: final of, :final words) when of == entry && !signedIn) return _SignInAgain(words);
        if (links.holds(entry)) {
          if (signedIn && !_working) return _AlreadySignedIn(page);
          // "Back" to an earlier link opens a form of its own.
          return LinkForm(
            page,
            key: ValueKey(entry),
            entry: entry!,
            onWorking: _onWorking,
            onSecondStep: (proof) => _onSecondStep(entry, proof),
          );
        }
        // A member without a link: there is nothing to say.
        if (signedIn && page == LinkPage.join) return LeaveAtOnce((context) => openNow(GoRouter.of(context)));
        return _Unusable(page, signedIn: signedIn);
      },
    );
  }
}

/// The browser is signed in: nothing was sent, and the link stays usable.
class _AlreadySignedIn extends StatelessWidget {
  const _AlreadySignedIn(this.page);

  final LinkPage page;

  @override
  Widget build(BuildContext context) => AuthLayout(
    id: 'signed-in',
    title: page.title(context.l10n),
    intro: page.alreadySignedIn(context.l10n),
    strongIntro: true,
    children: [const SizedBox(height: 24), _OpenAccount(page)],
  );
}

/// The password is saved and the link used, and the time for the code has run out: the way on is the sign-in screen.
class _SignInAgain extends StatelessWidget {
  const _SignInAgain(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => AuthLayout(
    id: 'step-over',
    title: context.l10n.twoStepTitle,
    intro: words,
    strongIntro: true,
    children: [
      const SizedBox(height: 24),
      _WayOn(id: 'way-out', label: context.l10n.screensJoinSignIn, url: '/signin', variant: ButtonVariant.primary),
    ],
  );
}

/// One screen for every link that cannot be used, whatever the reason.
class _Unusable extends ConsumerWidget {
  const _Unusable(this.page, {required this.signedIn});

  final LinkPage page;
  final bool signedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    return AuthLayout(
      id: 'unusable',
      title: page.unusableTitle(texts),
      // Another link would come by email.
      intro: ref.watch(demoProvider) == null ? page.unusableIntro(texts) : texts.demoNoEmail,
      strongIntro: true,
      children: [
        const SizedBox(height: 24),
        _WayOn(id: 'way-out', label: page.wayOut(texts), url: page.wayOutPath, variant: ButtonVariant.primary),
        if (signedIn) ...[const SizedBox(height: 14), _OpenAccount(page, variant: ButtonVariant.secondary)],
      ],
    );
  }
}

class _OpenAccount extends StatelessWidget {
  const _OpenAccount(this.page, {this.variant = ButtonVariant.primary});

  final LinkPage page;
  final ButtonVariant variant;

  @override
  Widget build(BuildContext context) =>
      _WayOn(id: 'open-account', label: page.openAccount(context.l10n), url: '/now', variant: variant);
}

class _WayOn extends StatelessWidget {
  const _WayOn({required this.id, required this.label, required this.url, required this.variant});

  final String id;
  final String label;
  final String url;
  final ButtonVariant variant;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
    child: ArcadeButton.link(
      id: id,
      label: label,
      url: url,
      variant: variant,
      size: ButtonSize.lg,
      block: true,
      onPressed: () => context.go(url),
    ),
  );
}
