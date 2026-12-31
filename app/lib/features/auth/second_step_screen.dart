import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/server_message.dart';
import '../../core/form/form_problem.dart';
import '../../core/l10n/l10n.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import '../../shell/code_field.dart';
import '../../shell/password_controller.dart';
import 'auth_layout.dart';
import 'form_note.dart';

enum _Field { code }

/// The second step of a sign-in: the code of the authenticator app, or a recovery code. It stands in the place of the
/// form that brought the [proof], at the same address.
///
/// The proof lives in the state of the screen around this one, and the code in its field, until the request goes. When
/// somebody is signed in, that screen or the router leaves.
class SecondStepScreen extends ConsumerStatefulWidget {
  const SecondStepScreen({
    super.key,
    required this.proof,
    required this.compact,
    required this.intro,
    required this.onBack,
    required this.onOver,
    this.onWorking,
  });

  final String proof;

  /// As the screen before: see [AuthLayout.compact].
  final bool compact;
  final String intro;

  /// Back to the password. The proof is to be forgotten.
  final VoidCallback onBack;

  /// The proof cannot be used any more, in the server's words. The person starts again with their password.
  final ValueChanged<String> onOver;

  /// Told when a request starts and when it has ended.
  final ValueChanged<bool>? onWorking;

  @override
  ConsumerState<SecondStepScreen> createState() => _SecondStepScreenState();
}

class _SecondStepScreenState extends ConsumerState<SecondStepScreen> {
  final _code = PasswordController();
  final _node = FocusNode();
  final _sending = OnceGuard();

  /// Who goes back does not want the answer any more, and can sign in again at once.
  final _left = CancelToken();
  CodeKind _kind = CodeKind.app;
  FormNote<_Field>? _note;

  @override
  void initState() {
    super.initState();
    // The one thing to do here. The heading does not get the focus, so a screen reader is told where it is.
    focusWhenAnswered(_node);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) announce(widget.intro);
    });
  }

  @override
  void dispose() {
    _left.cancel();
    _code
      ..clear()
      ..dispose();
    _node.dispose();
    _sending.dispose();
    super.dispose();
  }

  void _show(FormNote<_Field> note) {
    setState(() => _note = note);
    focusWhenAnswered(_node);
  }

  void _change() {
    if (_sending.busy) return;
    _code.clear();
    setState(() {
      _kind = _kind.other;
      _note = null;
    });
    focusWhenAnswered(_node);
  }

  void _submit() {
    if (_sending.busy) return;
    readBrowserFields();
    final code = _code.text.trim();
    final kind = _kind;
    if (codeProblem(context.l10n, code, kind) != null) {
      return _show(FormNote((texts) => codeProblem(texts, code, kind) ?? '', field: _Field.code));
    }
    setState(() => _note = null);
    unawaited(_sending.run(() => _send(code)));
  }

  Future<void> _send(String code) async {
    final onWorking = widget.onWorking;
    onWorking?.call(true);
    try {
      await ref.read(sessionProvider.notifier).completeSignIn(proof: widget.proof, code: code, cancelToken: _left);
    } on RequestFailure catch (failure) {
      if (!mounted) return;
      switch (failure) {
        case ServerMessage(status: 410, :final text):
          widget.onOver(text);
        case ServerMessage(isExpectedRefusal: true, :final text, code: final reason):
          // After a wait, the digits of the app are others. A recovery code is still good then.
          if (reason == 'wrong_code' || _kind == CodeKind.app) _code.clear();
          _show(FormNote.server(text, context.l10n, field: _Field.code));
        default:
          _show(FormNote((texts) => texts.screensSignInUnavailable, field: _Field.code));
      }
    } finally {
      onWorking?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final gaps = widget.compact ? AuthGaps.compact(context) : AuthGaps.sunset(context);
    return AuthLayout(
      id: 'second-step',
      compact: widget.compact,
      focusOnOpen: false,
      title: texts.twoStepTitle,
      look: widget.compact ? HeadingLook.h2 : HeadingLook.h1,
      intro: widget.intro,
      strongIntro: true,
      onBack: widget.onBack,
      children: [
        FormNoteRegion(id: 'second-step', note: _note, above: gaps.form, below: gaps.field),
        ListenableBuilder(
          listenable: _sending,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PasswordGroup(
                onDisposeAction: AutofillContextAction.cancel,
                child: CodeField(
                  id: 'code',
                  kind: _kind,
                  controller: _code,
                  focusNode: _node,
                  invalidBecause: _note.about(_Field.code, texts),
                  busy: _sending.busy,
                  onSubmitted: _submit,
                ),
              ),
              SizedBox(height: gaps.start),
              Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
                child: ArcadeButton(
                  id: 'second-step',
                  label: texts.screensSignInTitle,
                  variant: ButtonVariant.primary,
                  size: ButtonSize.lg,
                  block: true,
                  busy: _sending.busy,
                  onPressed: _submit,
                ),
              ),
              const SizedBox(height: 16),
              CodeKindKey(id: 'code.kind', kind: _kind, busy: _sending.busy, onPressed: _change),
            ],
          ),
        ),
        const SizedBox(height: 26),
        const DashedRule(),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: TextLink(texts.serverBack, id: 'back', url: '/signin', onPressed: widget.onBack),
        ),
      ],
    );
  }
}
