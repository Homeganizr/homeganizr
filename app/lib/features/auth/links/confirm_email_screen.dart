import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/form/form_problem.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import '../../../core/routing/gates.dart';
import '../../../core/server/server_health.dart';
import '../../../core/session/session.dart';
import '../../../design/design.dart';
import '../../../shell/password.dart';
import '../../../shell/password_again.dart';
import '../../../shell/password_controller.dart';
import '../auth_layout.dart';
import '../auth_writes.dart';
import '../form_note.dart';
import 'email_links.dart';

enum _Field { password }

/// The page that the link in the email to a new address opens. It asks for the password of the account: the mailbox of a
/// mistyped address is a stranger's, and their link alone must change nothing.
///
/// It is the same whoever is signed in, or nobody, and it signs nobody in.
class ConfirmEmailScreen extends ConsumerStatefulWidget {
  const ConfirmEmailScreen({super.key});

  @override
  ConsumerState<ConfirmEmailScreen> createState() => _ConfirmEmailScreenState();
}

class _ConfirmEmailScreenState extends ConsumerState<ConfirmEmailScreen> {
  final _password = PasswordController();
  final _node = FocusNode();
  final _sending = OnceGuard();

  /// What went wrong, and with which link.
  (String, FormNote<_Field>)? _note;

  /// The link that was used here: "Back" to another one shows that one.
  String? _confirmed;

  @override
  void dispose() {
    _password.dispose();
    _node.dispose();
    _sending.dispose();
    super.dispose();
  }

  void _show(String entry, FormNote<_Field> note) {
    if (!mounted) return;
    setState(() => _note = (entry, note));
    if (note.field != null) focusWhenAnswered(_node);
  }

  void _confirm(String entry) => unawaited(
    _sending.run(() async {
      readBrowserFields();
      final links = ref.read(emailLinksProvider);
      final token = links.tokenOf(entry);
      if (token == null) return;
      final texts = context.l10n;
      if (passwordAgainProblem(texts, _password.text) != null) {
        return _show(
          entry,
          FormNote((texts) => passwordAgainProblem(texts, _password.text) ?? '', field: _Field.password),
        );
      }
      setState(() => _note = null);
      final outcome = await ref.read(authWritesProvider).confirmEmail(token: token, password: _password.text);
      switch (outcome) {
        case Done():
          if (mounted) setState(() => _confirmed = entry);
          _forgetPassword();
          links.forget(entry);
        case Refused(status: 410):
          _forgetPassword();
          links.forget(entry);
        case Refused(code: 'wrong_password'):
          _forgetPassword();
          _show(entry, FormNote((texts) => texts.passwordAgainWrong, field: _Field.password));
        case Refused(:final words, :final code):
          if (code == 'too_many_attempts') _forgetPassword();
          _show(
            entry,
            words == null
                ? FormNote((texts) => texts.screensConfirmEmailUnavailable)
                : FormNote.server(words, texts, field: code == 'too_many_attempts' ? _Field.password : null),
          );
        // Somebody signed in or out meanwhile. The link says what became of it.
        case Dropped():
          _forgetPassword();
      }
    }),
  );

  void _forgetPassword() {
    if (mounted) _password.clear();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final links = ref.watch(emailLinksProvider);
    final isDemo = ref.watch(demoProvider) != null;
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
            intro: isDemo ? texts.demoNoEmail : texts.screensConfirmEmailUnusable,
            strongIntro: true,
            children: [
              const SizedBox(height: 24),
              _WayOn(signedIn: signedIn),
            ],
          );
        }
        final gaps = AuthGaps.compact(context);
        final note = switch (_note) {
          (final about, final note) when about == entry => note,
          _ => null,
        };
        return AuthLayout(
          key: ValueKey(entry),
          id: 'form',
          title: texts.screensConfirmEmailTitle,
          intro: texts.screensConfirmEmailIntro,
          strongIntro: true,
          children: [
            FormNoteRegion(id: 'link', note: note, above: gaps.form, below: gaps.field),
            PasswordGroup(
              onDisposeAction: AutofillContextAction.cancel,
              child: FreshPasswordField(
                controller: _password,
                focusNode: _node,
                builder: (node) => PasswordField(
                  label: texts.passwordAgainLabel,
                  words: texts.showHidePassword,
                  controller: _password,
                  focusNode: node,
                  hint: texts.screensConfirmEmailPasswordHint,
                  hintBefore: true,
                  invalidBecause: note.about(_Field.password, texts),
                  busy: _sending.busy,
                  isNew: false,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) {
                    focusAtEnter(_node);
                    _confirm(entry);
                  },
                ),
              ),
            ),
            SizedBox(height: gaps.start),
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
