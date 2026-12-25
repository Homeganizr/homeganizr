import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import 'email_links.dart';

/// The pages that a link in an email opens, and what is different between them. `link_screen.dart` draws both.
enum LinkPage {
  /// A new member chooses a password.
  join(joinPath),

  /// A member chooses another password.
  reset(resetPasswordPath);

  const LinkPage(this.path);

  final String path;

  /// Uses the link. The answer sets the session cookie.
  Future<Me> send(SessionClient server, {required String token, required String password}) => switch (this) {
    join => server.acceptInvite(
      body: AcceptInviteRequest(token: token, password: password),
    ),
    reset => server.resetPassword(
      body: PasswordResetCompletion(token: token, password: password),
    ),
  };

  String title(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinTitle,
    reset => texts.screensResetTitle,
  };

  String passwordLabel(AppLocalizations texts) => switch (this) {
    join => texts.screensSignInPassword,
    reset => texts.screensResetPassword,
  };

  String submit(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinSubmit,
    reset => texts.screensResetSubmit,
  };

  String alreadySignedIn(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinAlreadySignedIn,
    reset => texts.screensResetAlreadySignedIn,
  };

  String openAccount(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinOpenAccount,
    reset => texts.screensResetOpenAccount,
  };

  String unavailable(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinUnavailable,
    reset => texts.screensResetUnavailable,
  };

  String unusableTitle(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinUnusableTitle,
    reset => texts.screensResetUnusableTitle,
  };

  String unusableIntro(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinUnusableIntro,
    reset => texts.screensResetUnusableIntro,
  };

  /// The way on from a link that cannot be used.
  String wayOut(AppLocalizations texts) => switch (this) {
    join => texts.screensJoinSignIn,
    reset => texts.screensResetNewLink,
  };

  String get wayOutPath => switch (this) {
    join => '/signin',
    reset => '/forgot-password',
  };
}
