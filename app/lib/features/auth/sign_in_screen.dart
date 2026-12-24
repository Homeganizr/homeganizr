import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/server_message.dart';
import '../../core/l10n/l10n.dart';
import '../../core/session/not_saved.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'auth_layout.dart';
import 'form_note.dart';
import 'household_creation.dart';
import 'password.dart';
import 'press_start.dart';
import 'server/server_line.dart';
import 'typed_email.dart';

enum _Field { email, password }

const _forgotPath = '/forgot-password';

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
  FormNote<_Field>? _note;

  /// The last refusal was a pause after too many tries.
  bool _paused = false;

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

  void _show(FormNote<_Field> note, {bool paused = false}) {
    setState(() {
      _note = note;
      _paused = paused;
    });
    _nodes[note.field]!.requestFocus();
  }

  /// Enter in a field. Flutter takes the focus away from the field at that key; a browser does not.
  void _submitFrom(_Field field) {
    _nodes[field]!.requestFocus();
    _submit();
  }

  void _submit() {
    if (_sending.busy) return;
    readBrowserFields();
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      return _show(
        FormNote((texts) => texts.screensSignInIncomplete, field: email.isEmpty ? _Field.email : _Field.password),
      );
    }
    setState(() => _note = null);
    unawaited(_sending.run(() => _send(email, password)));
  }

  Future<void> _send(String email, String password) async {
    try {
      final entered = await ref.read(sessionProvider.notifier).signIn(email: email, password: password);
      // The password was right: the browser or the phone may offer to keep it.
      if (entered) TextInput.finishAutofillContext();
    } on RequestFailure catch (failure) {
      if (!mounted) return;
      // The server's words for a refusal: wrong email or password, too many tries.
      if (failure is ServerMessage && failure.isExpectedRefusal) {
        _show(
          FormNote.server(failure.text, context.l10n, field: _Field.email),
          paused: failure.code == 'too_many_attempts',
        );
      } else {
        _show(FormNote((texts) => texts.screensSignInUnavailable, field: _Field.email));
      }
    }
  }

  /// The email typed here goes along in memory, never in the address.
  void _forgot() {
    ref.read(typedEmailProvider.notifier).keep(_email.text);
    context.go(_forgotPath);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final type = context.type;
    final gaps = AuthGaps.sunset(context);
    final note = _note;
    // A pause is answered the same for every email, and so is this way out of it.
    final wayOut = _paused && note?.words(texts) != null
        ? TextSpan(
            children: richText(texts.screensSignInPausedWayOut, {
              'reset': (children) => TextLink.span(
                context,
                TextSpan(children: children).toPlainText(),
                id: 'forgot.paused',
                url: _forgotPath,
                onPressed: _forgot,
              ),
            }),
          )
        : null;
    final creationOpen = ref.watch(householdCreationStateProvider.select((answer) => answer.data?.open ?? false));

    return AuthLayout(
      compact: false,
      title: texts.screensSignInTitle,
      heading: texts.screensSignInWelcome,
      look: HeadingLook.h1,
      kicker: texts.screensSignInPlayer,
      intro: texts.screensSignInIntro,
      children: [
        const _NotSavedLines(),
        FormNoteRegion(id: 'signin', note: note, more: wayOut, above: gaps.form, below: gaps.field),
        ListenableBuilder(
          listenable: _sending,
          builder: (context, _) => AutofillGroup(
            // Only a password that was right is worth keeping: see _send.
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ArcadeTextInput(
                  busy: _sending.busy,
                  id: 'email',
                  label: texts.screensSignInEmail,
                  placeholder: texts.screensSignInEmailPlaceholder,
                  controller: _email,
                  focusNode: _nodes[_Field.email],
                  invalidBecause: switch (note.about(_Field.email, texts)) {
                    final words? when _paused => '$words ${_plain(texts.screensSignInPausedWayOut)}',
                    final words => words,
                  },
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.username, AutofillHints.email],
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitFrom(_Field.email),
                ),
                SizedBox(height: gaps.field),
                PasswordField(
                  busy: _sending.busy,
                  label: texts.screensSignInPassword,
                  words: texts.showHidePassword,
                  controller: _password,
                  focusNode: _nodes[_Field.password],
                  invalidBecause: note.about(_Field.password, texts),
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submitFrom(_Field.password),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: gaps.start),
        PressStart(texts.screensSignInPress),
        SizedBox(height: gaps.press),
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
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: TextLink(texts.screensSignInForgot, id: 'forgot', url: _forgotPath, onPressed: _forgot),
        ),
        const SizedBox(height: 26),
        const DashedRule(),
        const SizedBox(height: 18),
        ArcadeText(texts.screensSignInHelp, style: type.small),
        if (creationOpen) ...[
          const SizedBox(height: 14),
          ArcadeText.rich(
            TextSpan(
              children: [
                TextSpan(text: '${texts.screensSignInStartPrompt} '),
                TextLink.span(
                  context,
                  texts.screensSignInStartLink,
                  id: 'create',
                  url: '/create',
                  onPressed: () => context.go('/create'),
                ),
              ],
            ),
            style: type.small,
          ),
        ],
        if (!kIsWeb) ...[const SizedBox(height: 14), const ServerLine()],
      ],
    );
  }
}

/// A text with tags, without them.
String _plain(String message) => TextSpan(children: richText(message, const {})).toPlainText();

/// What the last sign-out possibly left unsaved. The region is empty in the first frame, so that a screen reader is
/// already listening when it fills.
class _NotSavedLines extends ConsumerStatefulWidget {
  const _NotSavedLines();

  @override
  ConsumerState<_NotSavedLines> createState() => _NotSavedLinesState();
}

class _NotSavedLinesState extends ConsumerState<_NotSavedLines> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final lost = ref.watch(notSavedProvider);
    return NoteRegion(
      id: 'not-saved',
      child: !_ready || lost.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ArcadeSpace.s2,
              children: [
                for (final kind in NotSaved.values)
                  if (lost.contains(kind))
                    Note(switch (kind) {
                      NotSaved.count => texts.screensSignInCountNotSaved,
                      NotSaved.picture => texts.screensSignInPictureNotSaved,
                    }),
              ],
            ),
    );
  }
}
