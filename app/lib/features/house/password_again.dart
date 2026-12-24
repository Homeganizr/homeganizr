import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/form/browser_copies.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../design/design.dart';
import 'parts/keep_focus.dart';

/// The longest password that the API takes, counted in characters as it counts them.
const maxPasswordLength = 256;

/// What is wrong with [password] before it is sent, or null when it can go.
String? passwordProblem(AppLocalizations texts, String password) => password.isEmpty
    ? texts.passwordAgainNeeded
    : password.runes.length > maxPasswordLength
    ? texts.screensCreatePasswordLong(max: '$maxPasswordLength')
    : null;

/// What the server said about the password, or null when it refused something else. Empty the field then: the other
/// fields stay.
String? passwordRefusal(AppLocalizations texts, Refused<Object?> refused, {required String failed}) =>
    switch (refused.code) {
      'wrong_password' => texts.passwordAgainWrong,
      // A wait after too many tries, in the server's own words.
      'too_many_attempts' => refused.words ?? failed,
      _ => null,
    };

/// Holds what is typed in a [PasswordAgain]. After [clear] the field is a new one.
///
/// To empty the text is not enough: the field's undo gives it back, and the browser's own field still holds it.
class PasswordController extends TextEditingController {
  int _round = 0;

  @override
  void clear() {
    _round++;
    super.clear();
  }
}

/// "Your password", asked again by the forms that open a new way into the household (a token, an invite): the last
/// field of the form.
///
/// It keeps nothing. The [controller] belongs to the form, which reads it when it sends, and empties it after a success
/// and after a refused password.
class PasswordAgain extends StatelessWidget {
  const PasswordAgain({
    super.key,
    required this.id,
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.busy,
    required this.onChanged,
    required this.onSubmitted,
  });

  /// Its name for tests is `field.<id>`. Two forms on one screen have it, so give each its own ("member.password").
  final String id;
  final PasswordController controller;
  final FocusNode focusNode;

  /// What the note at the field says: `FormProblem.at`.
  final String? error;

  /// The form's request is on its way: the field keeps the focus and does not change.
  final bool busy;

  /// Something was typed: `FormProblem.changed`.
  final VoidCallback onChanged;

  /// Enter. The field has the focus again when this is called.
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    // The group stays when the field is replaced. At the end of a group the browser closes whatever field is being typed
    // in, so that must wait until the form goes. Nothing of it is kept then.
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _FreshField(
          key: ValueKey(controller._round),
          node: focusNode,
          builder: (node) => ArcadeTextInput(
            id: id,
            label: texts.passwordAgainLabel,
            hint: texts.passwordAgainLine,
            controller: controller,
            focusNode: node,
            password: true,
            autocorrect: false,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.go,
            busy: busy,
            error: error,
            onChanged: (_) => onChanged(),
            onSubmitted: (_) {
              // Flutter takes the focus away from a field at Enter; a browser does not.
              focusNode.requestFocus();
              onSubmitted();
            },
          ),
        ),
      ),
    );
  }
}

/// A field that took the place of another one with the same [node]. When the node has the focus already, neither the new
/// field nor the browser is told, and nothing can be typed in it. So the field starts without the node, and the focus
/// comes back to it once it is on the page.
class _FreshField extends StatefulWidget {
  const _FreshField({super.key, required this.node, required this.builder});

  final FocusNode node;
  final Widget Function(FocusNode? node) builder;

  @override
  State<_FreshField> createState() => _FreshFieldState();
}

class _FreshFieldState extends State<_FreshField> {
  late bool _hasNode = !widget.node.hasFocus;

  @override
  void initState() {
    super.initState();
    // Once the field before this one is gone: as it goes, the browser may still make a copy.
    WidgetsBinding.instance.addPostFrameCallback((_) => emptyPasswordCopies());
    if (_hasNode) return;
    // To nowhere. By itself it would go back to what had it before, the key that was pressed.
    widget.node.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _hasNode = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Not when the person went on to something else meanwhile.
        if (mounted && keyboardIsNowhere) widget.node.requestFocus();
      });
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_hasNode ? widget.node : null);
}
