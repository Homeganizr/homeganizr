import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../base/secret_on_screen.dart';
import 'button.dart';
import 'text_input.dart';

/// The words of the key beside a password. The longer ones name the field for a screen reader ("Show password").
typedef ShowHideWords = ({String show, String hide, String showName, String hideName});

/// A password, hidden until its key shows it. [busy] hides it again, and it cannot change until the request has ended.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    this.id = 'password',
    required this.label,
    required this.words,
    required this.controller,
    this.focusNode,
    this.hint,
    this.hintBefore = false,
    this.error,
    this.invalidBecause,
    this.busy = false,
    this.isNew = false,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
  });

  /// Its name for tests: `field.<id>`, and `button.<id>.show` for the key.
  final String id;
  final String label;
  final ShowHideWords words;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String? hint;
  final bool hintBefore;

  /// See [ArcadeTextInput.error] and [ArcadeTextInput.invalidBecause].
  final String? error;
  final String? invalidBecause;
  final bool busy;

  /// A password that the person chooses now, not the one they have: password managers offer to make one.
  final bool isNew;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _shown = false;
  final _secret = SecretOnScreen();

  void _show(bool shown) => _secret.shows = _shown = shown;

  @override
  void dispose() {
    _secret.shows = false;
    super.dispose();
  }

  @override
  void didUpdateWidget(PasswordField old) {
    super.didUpdateWidget(old);
    if (widget.busy && !old.busy) _show(false);
  }

  @override
  Widget build(BuildContext context) => ArcadeTextInput(
    id: widget.id,
    label: widget.label,
    controller: widget.controller,
    focusNode: widget.focusNode,
    hint: widget.hint,
    hintBefore: widget.hintBefore,
    error: widget.error,
    invalidBecause: widget.invalidBecause,
    busy: widget.busy,
    password: true,
    revealed: _shown,
    autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password],
    textInputAction: widget.textInputAction,
    onChanged: widget.onChanged,
    onSubmitted: widget.onSubmitted,
    action: ArcadeButton(
      id: '${widget.id}.show',
      label: _shown ? widget.words.hide : widget.words.show,
      semanticLabel: _shown ? widget.words.hideName : widget.words.showName,
      size: ButtonSize.sm,
      onPressed: () => setState(() => _show(!_shown)),
    ),
  );
}
