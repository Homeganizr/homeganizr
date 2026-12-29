import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import '../../../core/routing/gates.dart';
import '../../../core/session/session.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
import '../auth_writes.dart';
import '../form_note.dart';
import 'email_links.dart';

/// The page that the link in the email to a new address opens. One press confirms the address: a program that only opens
/// links, as some mail servers do, confirms nothing.
///
/// It is the same whoever is signed in, or nobody, and it signs nobody in.
class ConfirmEmailScreen extends ConsumerStatefulWidget {
  const ConfirmEmailScreen({super.key});

  @override
  ConsumerState<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

class _ConfirmEmailScreenState extends ConsumerState<ConfirmEmailScreen> {
  final _sending = OnceGuard();
  FormNote<Never>? _note;

  /// The link that was used here: "Back" to another one shows that one.
  String? _confirmed;

  @override
  void dispose() {
    _sending.dispose();
    super.dispose();
  }

  void _confirm(String entry) => unawaited(
    _sending.run(() async {
      final links = ref.read(emailLinksProvider);
      final token = links.tokenOf(entry);
      if (token == null) return;
      setState(() => _note = null);
      final texts = context.l10n;
      final outcome = await ref.read(authWritesProvider).confirmEmail(token);
      switch (outcome) {
        case Done():
          if (mounted) setState(() => _confirmed = entry);
          links.forget(entry);
        case Refused(status: 410):
          links.forget(entry);
        case Refused(:final words):
          if (!mounted) return;
          setState(
            () => _note = words == null
                ? FormNote((texts) => texts.screensConfirmEmailUnavailable)
                : FormNote.server(words, texts),
          );
        // Somebody signed in or out meanwhile. The link says what became of it.
        case Dropped():
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final links = ref.watch(emailLinksProvider);
    final (known, signedIn) = ref.watch(sessionProvider.select((s) => (s is! SessionUnknown, s is SignedIn)));
    if (!known) return const SessionGate(member: false, child: SizedBox.shrink());
    return ListenableBuilder(
      listenable: Listenable.merge([links, _sending]),
      builder: (context, _) {
        final entry = links.entryAt(confirmEmailPath);
        if (entry != null && entry == _confirmed) {
          return AuthLayout(
            id: 'confirmed',
            title: texts.screensConfirmEmailDoneTitle,
            children: [
              SizedBox(height: AuthGaps.compact(context).intro),
              Semantics(
                container: true,
                role: SemanticsRole.status,
                child: ArcadeText(texts.screensConfirmEmailDone, style: context.type.body),
              ),
              const SizedBox(height: 24),
              _WayOn(signedIn: signedIn),
            ],
          );
        }
        if (entry == null || !links.holds(entry)) {
          return AuthLayout(
            id: 'unusable',
            title: texts.screensResetUnusableTitle,
            intro: texts.screensConfirmEmailUnusable,
            strongIntro: true,
            children: [
              const SizedBox(height: 24),
              _WayOn(signedIn: signedIn),
            ],
          );
        }
        final gaps = AuthGaps.compact(context);
        return AuthLayout(
          key: ValueKey(entry),
          id: 'form',
          title: texts.screensConfirmEmailTitle,
          intro: texts.screensConfirmEmailIntro,
          strongIntro: true,
          children: [
            FormNoteRegion(id: 'link', note: _note, above: gaps.form, below: gaps.field),
            Padding(
              padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
              child: ArcadeButton(
                id: 'submit',
                label: texts.screensConfirmEmailSubmit,
                variant: ButtonVariant.primary,
                size: ButtonSize.lg,
                block: true,
                busy: _sending.busy,
                onPressed: () => _confirm(entry),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// To the app, or to sign-in when nobody is signed in here.
class _WayOn extends StatelessWidget {
  const _WayOn({required this.signedIn});

  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    final url = signedIn ? '/me' : '/signin';
    return Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
      child: ArcadeButton.link(
        id: 'way-out',
        label: signedIn ? context.l10n.screensConfirmEmailOpenMe : context.l10n.screensJoinSignIn,
        url: url,
        variant: ButtonVariant.primary,
        size: ButtonSize.lg,
        block: true,
        onPressed: () => context.go(url),
      ),
    );
  }
}
