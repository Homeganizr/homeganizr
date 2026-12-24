import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/server_message.dart';
import '../../core/l10n/l10n.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/shell.dart';
import 'auth_layout.dart';
import 'press_start.dart';

enum _Field { email, password }

/// What the note above the fields says, and which field it is about. It is worded when it is drawn. Only [text], the
/// server's own words, comes as it is.
typedef _Problem = ({_Field field, bool incomplete, String? text});

/// The sign-in screen. The router leaves it as soon as somebody is signed in, for the address that they asked for.
///
/// The password lives in the field, in this state, until the request goes. It never enters a provider.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _nodes = {for (final field in _Field.values) field: FocusNode()};
  final _sending = OnceGuard();
  bool _showPassword = false;
  _Problem? _problem;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    _sending.dispose();
    super.dispose();
  }

  void _show(_Problem problem) {
    setState(() => _problem = problem);
    _nodes[problem.field]!.requestFocus();
  }

  /// Enter in a field. Flutter takes the focus away from the field at that key; a browser does not.
  void _submitFrom(_Field field) {
    _nodes[field]!.requestFocus();
    _submit();
  }

  void _submit() {
    if (_sending.busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      return _show((field: email.isEmpty ? _Field.email : _Field.password, incomplete: true, text: null));
    }
    setState(() => _problem = null);
    unawaited(_sending.run(() => _send(email, password)));
  }

  Future<void> _send(String email, String password) async {
    try {
      final entered = await ref.read(sessionProvider.notifier).signIn(email: email, password: password);
      // The password was right: the browser or the phone may offer to keep it.
      if (entered) TextInput.finishAutofillContext();
    } on RequestFailure catch (failure) {
      if (!mounted) return;
      _show((
        field: _Field.email,
        incomplete: false,
        // The server's words for a refusal: wrong email or password, too many tries.
        text: failure is ServerMessage && failure.isExpectedRefusal ? failure.text : null,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final isWide = context.isWide;
    final problem = _problem;
    final said = switch (problem) {
      null => null,
      (field: _, incomplete: true, text: _) => texts.screensSignInIncomplete,
      (field: _, incomplete: false, :final text) => text ?? texts.screensSignInUnavailable,
    };
    String? about(_Field field) => problem?.field == field ? said : null;
    final gap = isWide ? 18.0 : 12.0;
    final above = isWide ? 22.0 : 14.0;

    return AuthLayout(
      children: [
        if (isWide) SmallLabel(texts.screensSignInPlayer, tint: Tint.yellow),
        // The lines of the small heading are 2px higher than in the React app.
        SizedBox(height: isWide ? 10 : 5),
        ScreenHeading(
          title: texts.screensSignInTitle,
          child: Heading(
            texts.screensSignInWelcome,
            look: isWide ? HeadingLook.h1 : HeadingLook.h2,
            level: 1,
            id: 'page',
          ),
        ),
        SizedBox(height: isWide ? 12 : 5),
        ArcadeText(texts.screensSignInIntro, style: context.type.bodyDim),
        NoteRegion(id: 'signin', alert: true, gap: above, child: said == null ? null : Note(said)),
        SizedBox(height: said == null ? above : gap),
        AutofillGroup(
          // Only a password that was right is worth keeping: see _send.
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ArcadeTextInput(
                id: 'email',
                label: texts.screensSignInEmail,
                placeholder: texts.screensSignInEmailPlaceholder,
                controller: _email,
                focusNode: _nodes[_Field.email],
                invalidBecause: about(_Field.email),
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.username, AutofillHints.email],
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _submitFrom(_Field.email),
              ),
              SizedBox(height: gap),
              ArcadeTextInput(
                id: 'password',
                label: texts.screensSignInPassword,
                controller: _password,
                focusNode: _nodes[_Field.password],
                invalidBecause: about(_Field.password),
                password: !_showPassword,
                autocorrect: false,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _submitFrom(_Field.password),
                action: ArcadeButton(
                  id: 'password.show',
                  label: _showPassword ? texts.screensSignInHide : texts.screensSignInShow,
                  semanticLabel: _showPassword ? texts.screensSignInHidePassword : texts.screensSignInShowPassword,
                  size: ButtonSize.sm,
                  onPressed: () => setState(() => _showPassword = !_showPassword),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: isWide ? 24 : 14),
        PressStart(texts.screensSignInPress),
        SizedBox(height: isWide ? 10 : 6),
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: ListenableBuilder(
            listenable: _sending,
            builder: (context, _) => ArcadeButton(
              id: 'signin',
              label: texts.screensSignInTitle,
              variant: ButtonVariant.primary,
              size: ButtonSize.lg,
              block: true,
              busy: _sending.busy,
              onPressed: _submit,
            ),
          ),
        ),
        const SizedBox(height: 26),
        const DashedRule(),
        const SizedBox(height: 18),
        ArcadeText(texts.screensSignInHelp, style: context.type.small),
      ],
    );
  }
}
