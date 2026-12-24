import '../../core/l10n/l10n.dart';
import '../../design/design.dart';

const minPasswordLength = 10;
const maxPasswordLength = 256;

enum PasswordProblem { tooShort, tooLong }

/// Why a new password is refused before any request. It counts characters as the server does: an emoji is one.
PasswordProblem? newPasswordProblem(String password) => switch (password.runes.length) {
  < minPasswordLength => PasswordProblem.tooShort,
  > maxPasswordLength => PasswordProblem.tooLong,
  _ => null,
};

extension PasswordWords on AppLocalizations {
  String passwordProblem(PasswordProblem problem) => switch (problem) {
    PasswordProblem.tooShort => screensCreatePasswordShort,
    PasswordProblem.tooLong => screensCreatePasswordLong(max: '$maxPasswordLength'),
  };

  /// For the key of a [PasswordField].
  ShowHideWords get showHidePassword => (
    show: screensSignInShow,
    hide: screensSignInHide,
    showName: screensSignInShowPassword,
    hideName: screensSignInHidePassword,
  );
}
