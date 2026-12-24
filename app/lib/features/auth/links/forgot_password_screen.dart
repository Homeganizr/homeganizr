import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api.dart';
import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/api/server_message.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../auth_layout.dart';
import '../form_note.dart';
import '../typed_email.dart';

enum _Field { email }

/// "Forgot your password?": one field, filled with the email typed at sign-in. The answer is the same whatever the
/// email, so nothing here tells whether an account exists.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  late final _email = TextEditingController(text: ref.read(typedEmailProvider));
  final _node = FocusNode();
  final _sending = OnceGuard();
  FormNote<_Field>? _note;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    _node.dispose();
    _sending.dispose();
    super.dispose();
  }

  void _show(FormNote<_Field> note) {
    setState(() => _note = note);
    _node.requestFocus();
  }

  void _submit() {
    if (_sending.busy) return;
    final email = _email.text.trim();
    if (email.isEmpty) return _show(FormNote((texts) => texts.screensForgotMissing, field: _Field.email));
    setState(() => _note = null);
    unawaited(_sending.run(() => _send(email)));
  }

  Future<void> _send(String email) async {
    final texts = context.l10n;
    try {
      await ref.read(apiProvider).session.requestPasswordReset(body: PasswordResetRequest(email: email));
      if (!mounted) return;
      _email.text = email;
      setState(() => _sent = true);
    } on RequestFailure catch (failure) {
      if (!mounted) return;
      _show(
        failure is ServerMessage && failure.isExpectedRefusal
            ? FormNote.server(failure.text, texts, field: _Field.email)
            : FormNote((texts) => texts.screensForgotUnavailable, field: _Field.email),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final gaps = AuthGaps.compact(context);
    void toSignIn() => context.go('/signin');

    if (_sent) {
      return AuthLayout(
        id: 'sent',
        title: texts.screensForgotSentTitle,
        children: [
          SizedBox(height: gaps.intro),
          Semantics(
            container: true,
            role: SemanticsRole.status,
            child: ArcadeText(texts.screensForgotSent, style: context.type.body),
          ),
          const SizedBox(height: 24),
          _Main(
            child: ArcadeButton(
              id: 'again',
              label: texts.screensForgotAgain,
              variant: ButtonVariant.primary,
              size: ButtonSize.lg,
              block: true,
              onPressed: () => setState(() => _sent = false),
            ),
          ),
          const SizedBox(height: 26),
          const DashedRule(),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: TextLink(texts.screensForgotBackToSignIn, id: 'signin', url: '/signin', onPressed: toSignIn),
          ),
        ],
      );
    }

    return AuthLayout(
      id: 'form',
      title: texts.screensForgotTitle,
      intro: texts.screensForgotIntro,
      strongIntro: true,
      children: [
        FormNoteRegion(id: 'forgot', note: _note, above: gaps.form, below: gaps.field),
        AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: ArcadeTextInput(
            id: 'email',
            label: texts.screensSignInEmail,
            placeholder: texts.screensSignInEmailPlaceholder,
            controller: _email,
            focusNode: _node,
            invalidBecause: _note.about(_Field.email, texts),
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            textInputAction: TextInputAction.go,
            onSubmitted: (_) {
              // Flutter takes the focus away from the field at Enter; a browser does not.
              _node.requestFocus();
              _submit();
            },
          ),
        ),
        SizedBox(height: gaps.start),
        _Main(
          child: ListenableBuilder(
            listenable: _sending,
            builder: (context, _) => ArcadeButton(
              id: 'submit',
              label: texts.screensForgotSubmit,
              variant: ButtonVariant.primary,
              size: ButtonSize.lg,
              block: true,
              busy: _sending.busy,
              onPressed: _submit,
            ),
          ),
        ),
        SizedBox(height: gaps.field),
        ArcadeButton.link(
          id: 'signin',
          label: texts.screensForgotBackToSignIn,
          url: '/signin',
          block: true,
          onPressed: toSignIn,
        ),
      ],
    );
  }
}

/// The room for the slab of the main key.
class _Main extends StatelessWidget {
  const _Main({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
    child: child,
  );
}
