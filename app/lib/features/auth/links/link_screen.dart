import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/routing/gates.dart';
import '../../../core/session/session.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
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

  void _onWorking(bool working) {
    if (mounted) setState(() => _working = working);
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final links = ref.watch(emailLinksProvider);
    final (known, signedIn) = ref.watch(sessionProvider.select((s) => (s is! SessionUnknown, s is SignedIn)));
    if (!known) return const SessionGate(member: false, child: SizedBox.shrink());
    return ListenableBuilder(
      listenable: links,
      builder: (context, _) {
        final entry = links.entryAt(page.path);
        return switch (links.stateOf(entry)) {
          LinkState.ready when !signedIn || _working => LinkForm(
            page,
            // "Back" to an earlier link opens a form of its own.
            key: ValueKey(entry),
            entry: entry!,
            onWorking: _onWorking,
          ),
          LinkState.ready => _AlreadySignedIn(page),
          LinkState.refused => _Unusable(page, signedIn: signedIn),
          LinkState.absent when signedIn && page != LinkPage.reset => const _ToNow(),
          LinkState.absent => _Unusable(page, signedIn: signedIn),
        };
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

/// One screen for every link that cannot be used, whatever the reason.
class _Unusable extends StatelessWidget {
  const _Unusable(this.page, {required this.signedIn});

  final LinkPage page;
  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final onlyAccount = signedIn && page == LinkPage.confirm;
    return AuthLayout(
      id: 'unusable',
      title: page.unusableTitle(texts),
      intro: onlyAccount ? null : page.unusableIntro(texts),
      strongIntro: true,
      children: [
        const SizedBox(height: 24),
        if (!onlyAccount)
          _WayOn(id: 'way-out', label: page.wayOut(texts), url: page.wayOutPath, variant: ButtonVariant.primary),
        if (signedIn) ...[
          if (!onlyAccount) const SizedBox(height: 14),
          _OpenAccount(page, variant: onlyAccount ? ButtonVariant.primary : ButtonVariant.secondary),
        ],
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

/// A member at the page of a link without a link: there is nothing to say, so it leads to Now.
class _ToNow extends StatefulWidget {
  const _ToNow();

  @override
  State<_ToNow> createState() => _ToNowState();
}

class _ToNowState extends State<_ToNow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openNow(GoRouter.of(context));
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
