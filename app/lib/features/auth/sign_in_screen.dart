import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/gen/homeganizr_api.dart' show DemoSignIn;
import '../../core/api/server_message.dart';
import '../../core/form/form_problem.dart';
import '../../core/l10n/l10n.dart';
import '../../core/server/server_health.dart';
import '../../core/server/server_origin.dart';
import '../../core/session/not_saved.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/password.dart';
import 'auth_layout.dart';
import 'form_note.dart';
import 'press_start.dart';
import 'second_step_screen.dart';
import 'server/server_line.dart';
import 'typed_email.dart';

enum _Field { email, password }

const _forgotPath = '/forgot-password';

/// The sign-in screen. The router leaves it as soon as somebody is signed in, for the address that they asked for.
///
/// The password lives in the field, in this state, until the request goes. It never enters a provider. Neither does the
/// proof that leads to the second step.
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

  /// The password was right, and a code is needed: what the second step sends with it. Null while the form is shown.
  String? _proof;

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
    focusWhenAnswered(_nodes[note.field]!);
  }

  void _submitFrom(_Field field) {
    focusAtEnter(_nodes[field]!);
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
    } on SecondStepNeeded catch (step) {
      if (!mounted) return;
      TextInput.finishAutofillContext();
      _password.clear();
      setState(() {
        _paused = false;
        _proof = step.proof;
      });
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

  /// The proof is forgotten. The email is still there. [over] is why the step ended, in the server's words.
  void _backToPassword([String? over]) {
    setState(() {
      _proof = null;
      _note = over == null ? null : FormNote.server(over, context.l10n, field: _Field.password);
    });
    focusWhenAnswered(_nodes[_Field.password]!);
  }

  /// The sign-in of a public demo, which the server gives to everybody. It is only typed for the person.
  void _fill(DemoSignIn signIn) {
    _email.text = signIn.email;
    _password.text = signIn.password;
    setState(() => _note = null);
    announce(context.l10n.demoFilled);
  }

  /// The email typed here goes along in memory, never in the address.
  void _forgot() {
    ref.read(typedEmailProvider.notifier).keep(_email.text);
    context.go(_forgotPath);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    // The proof is for the server that gave it.
    ref.listen(serverOriginProvider, (_, _) => setState(() => _proof = null));
    if (_proof case final proof?) {
      return SecondStepScreen(
        proof: proof,
        compact: false,
        intro: texts.twoStepSignInIntro,
        onBack: _backToPassword,
        onOver: _backToPassword,
      );
    }
    final type = context.type;
    final gaps = AuthGaps.sunset(context);
    final note = _note;
    final demo = ref.watch(demoProvider);
    final signIn = ref.watch(isPublicDemoProvider) ? demo?.signIn : null;
    // A pause is answered the same for every email, and so is this way out of it. A demo sends no email.
    final hasWayOut = _paused && demo == null;
    final wayOut = hasWayOut && note?.words(texts) != null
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

    return AuthLayout(
      compact: false,
      focusOnOpen: false,
      title: texts.screensSignInTitle,
      heading: texts.screensSignInWelcome,
      look: HeadingLook.h1,
      kicker: texts.screensSignInPlayer,
      intro: texts.screensSignInIntro,
      children: [
        const _OpeningNotes(),
        if (signIn != null) ...[SizedBox(height: gaps.form), _DemoSignIn(signIn, onFill: () => _fill(signIn))],
        FormNoteRegion(id: 'signin', note: note, more: wayOut, above: gaps.form, below: gaps.field),
        // Open while the request is on its way: what is typed after Enter is not lost.
        PasswordGroup(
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
                invalidBecause: switch (note.about(_Field.email, texts)) {
                  final words? when hasWayOut => '$words ${plainText(texts.screensSignInPausedWayOut)}',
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
        ArcadeText(demo == null ? texts.screensSignInHelp : texts.demoNoEmail, style: type.small),
        if (!kIsWeb) ...[const SizedBox(height: 14), const ServerLine()],
      ],
    );
  }
}

/// The email and the password of a public demo, and the key that types them.
class _DemoSignIn extends StatelessWidget {
  const _DemoSignIn(this.signIn, {required this.onFill});

  final DemoSignIn signIn;
  final VoidCallback onFill;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    TextSpan strong(List<InlineSpan> children) => TextSpan(style: context.type.bodyStrong, children: children);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'note.demo.sign-in',
      child: Note.rich(
        TextSpan(
          children: [
            ...richText(texts.demoSignInEmail(email: signIn.email), {'b': strong}),
            const TextSpan(text: '\n'),
            ...richText(texts.demoSignInPassword(password: signIn.password), {'b': strong}),
          ],
        ),
        look: NoteLook.aside,
        title: texts.demoSignInTitle,
        action: ArcadeButton(id: 'demo-fill', label: texts.demoFill, size: ButtonSize.sm, onPressed: onFill),
      ),
    );
  }
}

/// Why the person is here, when they did not ask for it: the server was set up meanwhile. And what the last sign-out
/// possibly left unsaved. The region is empty in the first frame, so that a screen reader is already listening when it
/// fills.
class _OpeningNotes extends ConsumerStatefulWidget {
  const _OpeningNotes();

  @override
  ConsumerState<_OpeningNotes> createState() => _OpeningNotesState();
}

class _OpeningNotesState extends ConsumerState<_OpeningNotes> {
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
    final isDemo = ref.watch(demoProvider) != null;
    final lost = ref.watch(notSavedProvider);
    final isSetUp = ref.watch(sessionProvider.select((session) => session is SignedOut && session.afterFirstRun));
    final isDeleted = ref.watch(sessionProvider.select((session) => session is SignedOut && session.accountDeleted));
    return NoteRegion(
      id: 'opening',
      gap: AuthGaps.sunset(context).form,
      child: !_ready || (lost.isEmpty && !isSetUp && !isDeleted)
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ArcadeSpace.s2,
              children: [
                if (isDeleted) Note(isDemo ? texts.demoAccountDeleted : texts.screensSignInAccountDeleted),
                if (isSetUp) Note(texts.screensSignInAlreadySetUp),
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
