import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/form/form_problem.dart';
import '../core/l10n/l10n.dart';
import '../design/design.dart';
import 'password_controller.dart';

/// What the person types to prove that they have their second step.
enum CodeKind {
  /// The 6 digits that the authenticator app shows now.
  app,

  /// One of the codes that they kept.
  recovery;

  CodeKind get other => this == app ? recovery : app;
}

/// The longest code that the server reads.
const _maxCodeLength = 64;

final _digits = RegExp(r'^\d{6}$');
final _gaps = RegExp(r'[\s-]');

/// What is wrong with [code] before it is sent, or null when it can go. A code that cannot be right would count as a
/// wrong try.
String? codeProblem(AppLocalizations texts, String code, CodeKind kind) {
  final typed = code.replaceAll(_gaps, '');
  return switch (kind) {
    CodeKind.app => _digits.hasMatch(typed) ? null : texts.twoStepCodeNeeded,
    CodeKind.recovery => typed.isEmpty || code.length > _maxCodeLength ? texts.twoStepRecoveryNeeded : null,
  };
}

/// The code of the second step, at sign-in and in the forms on Me that ask for one.
///
/// It keeps nothing. The [controller] belongs to the form: empty it after a refused code, and when [kind] changes, so
/// that the field is a new one with the other keyboard. Put it in a `PasswordGroup`, as every field that is filled in by
/// the phone or the browser.
class CodeField extends StatefulWidget {
  const CodeField({
    super.key,
    required this.id,
    required this.kind,
    required this.controller,
    required this.focusNode,
    this.error,
    this.invalidBecause,
    required this.busy,
    this.onChanged,
    required this.onSubmitted,
  });

  /// Its name for tests is `field.<id>`.
  final String id;
  final CodeKind kind;
  final PasswordController controller;
  final FocusNode focusNode;

  /// See [ArcadeTextInput.error] and [ArcadeTextInput.invalidBecause].
  final String? error;
  final String? invalidBecause;
  final bool busy;
  final VoidCallback? onChanged;

  /// Enter. The field gets the focus back.
  final VoidCallback onSubmitted;

  @override
  State<CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<CodeField> {
  final _secret = SecretOnScreen();

  @override
  void initState() {
    super.initState();
    _tell();
  }

  @override
  void didUpdateWidget(CodeField old) {
    super.didUpdateWidget(old);
    _tell();
  }

  /// A recovery code works until it is used. The digits of the app are over in a moment.
  void _tell() => _secret.shows = widget.kind == CodeKind.recovery;

  @override
  void dispose() {
    _secret.shows = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final isApp = widget.kind == CodeKind.app;
    return FreshPasswordField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      builder: (node) => ArcadeTextInput(
        id: widget.id,
        label: isApp ? texts.twoStepCodeLabel : texts.twoStepRecoveryLabel,
        hint: isApp ? texts.twoStepCodeHint : texts.twoStepRecoveryHint,
        controller: widget.controller,
        focusNode: node,
        // The keyboard may learn nothing of it, and the person has to see what they copy.
        password: true,
        revealed: true,
        autocorrect: false,
        keyboardType: isApp ? TextInputType.number : TextInputType.visiblePassword,
        textCapitalization: isApp ? TextCapitalization.none : TextCapitalization.characters,
        autofillHints: isApp ? const [AutofillHints.oneTimeCode] : null,
        textInputAction: TextInputAction.go,
        busy: widget.busy,
        error: widget.error,
        invalidBecause: widget.invalidBecause,
        onChanged: (_) => widget.onChanged?.call(),
        onSubmitted: (_) {
          focusAtEnter(widget.focusNode);
          widget.onSubmitted();
        },
      ),
    );
  }
}

/// The quiet key under a [CodeField] that changes what it takes.
class CodeKindKey extends StatelessWidget {
  const CodeKindKey({super.key, required this.id, required this.kind, required this.busy, required this.onPressed});

  final String id;
  final CodeKind kind;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
      child: ArcadeButton(
        id: id,
        label: kind == CodeKind.app ? context.l10n.twoStepUseRecoveryKey : context.l10n.twoStepUseAppKey,
        variant: ButtonVariant.quiet,
        size: ButtonSize.sm,
        busy: busy,
        onPressed: onPressed,
      ),
    ),
  );
}
