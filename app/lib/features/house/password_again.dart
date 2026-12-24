import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';

/// The longest password that the API takes, counted in characters as it counts them.
const maxPasswordLength = 256;

/// What the note at the password field says. It is worded when it is drawn.
sealed class PasswordProblem {
  const PasswordProblem();

  /// What is wrong with [password] before it is sent, or null when it can go.
  static PasswordProblem? before(String password) => password.isEmpty
      ? const PasswordNeeded()
      : password.runes.length > maxPasswordLength
      ? const PasswordTooLong()
      : null;
}

final class PasswordNeeded extends PasswordProblem {
  const PasswordNeeded();
}

final class PasswordTooLong extends PasswordProblem {
  const PasswordTooLong();
}

/// The server refused it.
final class PasswordWrong extends PasswordProblem {
  const PasswordWrong();
}

/// The server's own words, for a wait after too many tries.
final class PasswordRefused extends PasswordProblem {
  const PasswordRefused(this.text);

  final String text;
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
    required this.problem,
    required this.busy,
    required this.onChanged,
    required this.onSubmitted,
  });

  /// Its name for tests is `field.<id>`. Two forms on one screen have it, so give each its own ("member.password").
  final String id;
  final TextEditingController controller;
  final FocusNode focusNode;
  final PasswordProblem? problem;

  /// The form's request is on its way: the field keeps the focus and does not change.
  final bool busy;

  /// Something was typed: take the [problem] away.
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
      error: switch (problem) {
        null => null,
        PasswordNeeded() => texts.passwordAgainNeeded,
        PasswordTooLong() => texts.screensCreatePasswordLong(max: '$maxPasswordLength'),
        PasswordWrong() => texts.passwordAgainWrong,
        PasswordRefused(:final text) => text,
      },
      onChanged: (_) => onChanged(),
      onSubmitted: (_) {
        // Flutter takes the focus away from a field at Enter; a browser does not.
        focusNode.requestFocus();
        onSubmitted();
      },
    );
  }
}
