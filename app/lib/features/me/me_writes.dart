import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/members.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import 'devices_query.dart';
import 'email_change_query.dart';

part 'me_writes.g.dart';

@Riverpod(keepAlive: true)
MeWrites meWrites(Ref ref) => MeWrites(ref);

/// What a member changes about themselves. The language is `Session.chooseLanguage`.
class MeWrites {
  MeWrites(this._ref);
  final Ref _ref;

  Session get _session => _ref.read(sessionProvider.notifier);

  Future<Outcome<Me>> timeFormat(TimeFormat format) => write(
    _ref,
    (api) => api.session.updateMe(body: UpdateMeRequest(timeFormat: format)),
    after: (me) => me == null ? null : _session.updated(me),
  );

  /// Null keeps the name or the colour as it is.
  Future<Outcome<Me>> profile({String? name, MemberColour? colour}) => write(
    _ref,
    (api) => api.session.updateMyProfile(
      body: UpdateMyProfileRequest(name: name, colour: colour),
    ),
    after: (me) {
      if (me != null) _session.updated(me);
      // Also after a refusal: another member may have the colour by now.
      _ref.read(householdMembersProvider.notifier).reread();
    },
    busyWords: true,
  );

  /// The answer sets a new session cookie, as that of "Sign out everywhere else" does.
  Future<Outcome<void>> password({required String current, required String next}) => write(
    _ref,
    (api) => _session.signOutOthers(() => _changePassword(api, current: current, next: next)),
    after: (_) {
      _ref.read(myDevicesProvider.notifier).reread();
      _ref.read(myEmailChangeProvider.notifier).reread();
    },
    busyWords: true,
  );

  Future<Outcome<EmailChange>> askForEmail({required String password, required String email}) => write(
    _ref,
    (api) => api.session.requestMyEmailChange(
      body: RequestMyEmailChangeRequest(password: PasswordAgain(password), email: email),
    ),
    after: (change) {
      final waiting = _ref.read(myEmailChangeProvider.notifier);
      change == null ? waiting.reread() : waiting.put(EmailChangeState(waiting: change));
    },
    busyWords: true,
  );

  Future<Outcome<void>> cancelEmail() => write(
    _ref,
    (api) => api.session.cancelMyEmailChange(),
    after: (_) => _ref.read(myEmailChangeProvider.notifier).reread(),
    busyWords: true,
  );

  /// The session ends with the answer, so a deletion that is done comes back as [Dropped].
  Future<Outcome<void>> deleteAccount({required String password}) => write(
    _ref,
    (api) => _session.deleteAccount(() => _deleteAccount(api, password: password)),
    // Refused: another member may own the household by now.
    after: (_) => _ref.read(householdMembersProvider.notifier).reread(),
    busyWords: true,
  );
}

Future<void> _deleteAccount(HomeganizrApi api, {required String password}) => _withPatience(
  (cancel) => api.session.deleteMyAccount(
    body: DeleteMyAccountRequest(password: PasswordAgain(password)),
    cancelToken: cancel,
  ),
);

/// A request without an answer is given up after as long as a sign-out: until then, "Sign out" waits for it.
Future<void> _changePassword(HomeganizrApi api, {required String current, required String next}) => _withPatience(
  (cancel) => api.session.changeMyPassword(
    body: ChangeMyPasswordRequest(password: PasswordAgain(current), newPassword: next),
    cancelToken: cancel,
  ),
);

Future<void> _withPatience(Future<void> Function(CancelToken cancel) send) async {
  final cancel = CancelToken();
  final timer = Timer(Session.patience, cancel.cancel);
  try {
    await send(cancel);
  } finally {
    timer.cancel();
  }
}
