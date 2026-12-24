import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../password.dart';
import 'email_links.dart';

/// The pages that a link in an email opens, and what is different between them. `link_screen.dart` draws all three.
enum LinkPage {
  /// The password chosen at "create a household" is asked again.
  confirm(confirmPath, passwordCode: 'confirmation_password_mismatch'),

  /// A new member chooses a password.
  join(joinPath, passwordCode: 'password_too_short'),

  /// A member chooses another password.
  reset(resetPasswordPath, passwordCode: 'password_too_short');

  const LinkPage(this.path, {required this.passwordCode});

  final String path;

  /// The server's code for a refusal that is about the password. Every other refusal is about the whole form.
  final String passwordCode;

  bool get isNewPassword => this != confirm;

  /// Uses the link. The answer sets the session cookie.
  Future<Me> send(SessionClient server, {required String token, required String password}) => switch (this) {
    confirm => server.confirmHousehold(
      body: ConfirmHouseholdRequest(token: token, password: password),
    ),
    join => server.acceptInvite(
      body: AcceptInviteRequest(token: token, password: password),
    ),
    reset => server.resetPassword(
      body: PasswordResetCompletion(token: token, password: password),
    ),
  };

  /// Why [password] is not sent, or null. The words are made when they are drawn.
  String Function(AppLocalizations texts)? problemWith(String password) {
    if (password.isEmpty) return passwordHint;
    final problem = newPasswordProblem(password);
    // At /confirm, one that is too short is simply not the password that was chosen: the server says so.
    if (problem == null || (this == confirm && problem == PasswordProblem.tooShort)) return null;
    return (texts) => texts.passwordProblem(problem);
  }

  String title(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationTitle,
    join => texts.screensJoinTitle,
    reset => texts.screensResetTitle,
  };

  String passwordLabel(AppLocalizations texts) =>
      this == reset ? texts.screensResetPassword : texts.screensSignInPassword;

  String passwordHint(AppLocalizations texts) =>
      this == confirm ? texts.screensConfirmationPasswordHint : texts.screensCreatePasswordHint;

  String submit(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationSubmit,
    join => texts.screensJoinSubmit,
    reset => texts.screensResetSubmit,
  };

  String alreadySignedIn(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationAlreadySignedIn,
    join => texts.screensJoinAlreadySignedIn,
    reset => texts.screensResetAlreadySignedIn,
  };

  String openAccount(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationOpenAccount,
    join => texts.screensJoinOpenAccount,
    reset => texts.screensResetOpenAccount,
  };

  String unavailable(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationUnavailable,
    join => texts.screensJoinUnavailable,
    reset => texts.screensResetUnavailable,
  };

  String unusableTitle(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationUnusableTitle,
    join => texts.screensJoinUnusableTitle,
    reset => texts.screensResetUnusableTitle,
  };

  String unusableIntro(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationUnusableIntro,
    join => texts.screensJoinUnusableIntro,
    reset => texts.screensResetUnusableIntro,
  };

  /// The way on from a link that cannot be used.
  String wayOut(AppLocalizations texts) => switch (this) {
    confirm => texts.screensConfirmationNewLink,
    join => texts.screensJoinSignIn,
    reset => texts.screensResetNewLink,
  };

  String get wayOutPath => switch (this) {
    confirm => '/create',
    join => '/signin',
    reset => '/forgot-password',
  };
}
