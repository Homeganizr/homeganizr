import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/form/form_problem.dart';
import '../core/l10n/l10n.dart';
import '../core/query/write.dart';
import '../design/design.dart';
import 'password.dart' show maxPasswordLength;
import 'password_controller.dart';

/// What is wrong with [password] before it is sent, or null when it can go.
String? passwordAgainProblem(AppLocalizations texts, String password) => password.isEmpty
    ? texts.passwordAgainNeeded
    : password.runes.length > maxPasswordLength
    ? texts.screensSetupPasswordLong(max: '$maxPasswordLength')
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

/// "Your password", asked again by the forms that open a new way into the household (a token, an invite) or change the
/// email: the last field of the form.
///
/// It keeps nothing. The [controller] belongs to the form, which reads it when it sends, and empties it after a success
/// and after a refused password.
///
/// Put it in a `PasswordGroup` that cancels when it goes, and that stays as long as the form's place on the page. At the
/// end of a group the browser closes whatever field is being typed in, in any form.
class PasswordAgainField extends StatelessWidget {
  const PasswordAgainField({
    super.key,
    required this.id,
    this.hint,
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.busy,
    required this.onChanged,
    required this.onSubmitted,
  });

  /// Its name for tests is `field.<id>`. Two forms on one screen have it, so give each its own ("member.password").
  final String id;

  /// Why it is asked. Null: a new way into the household opens.
  final String? hint;
  final PasswordController controller;
  final FocusNode focusNode;

  /// What the note at the field says: `FormProblem.at`.
  final String? error;

  /// The form's request is on its way: the field keeps the focus and does not change.
  final bool busy;

  /// Something was typed: `FormProblem.changed`.
  final VoidCallback onChanged;

  /// Enter. The field gets the focus back.
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return FreshPasswordField(
      controller: controller,
      focusNode: focusNode,
      builder: (node) => ArcadeTextInput(
        id: id,
        label: texts.passwordAgainLabel,
        hint: hint ?? texts.passwordAgainLine,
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
          focusAtEnter(focusNode);
          onSubmitted();
        },
      ),
    );
  }
}
