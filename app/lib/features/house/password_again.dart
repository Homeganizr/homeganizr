import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/l10n/l10n.dart';
import '../../core/query/write.dart';
import '../../design/design.dart';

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
  final TextEditingController controller;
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
    return ArcadeTextInput(
      id: id,
      label: texts.passwordAgainLabel,
      hint: texts.passwordAgainLine,
      controller: controller,
      focusNode: focusNode,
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
    );
  }
}
