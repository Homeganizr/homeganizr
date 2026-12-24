import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/write.dart';

part 'auth_writes.g.dart';

@Riverpod(keepAlive: true)
AuthWrites authWrites(Ref ref) => AuthWrites(ref);

/// The requests of the signed-out screens that ask for an email. Those that start a session go through `Session.enter`.
class AuthWrites {
  AuthWrites(this._ref);
  final Ref _ref;

  Future<Outcome<void>> askForHousehold(HouseholdSignup signup) =>
      write(_ref, (api) => api.session.requestHouseholdConfirmation(body: signup), after: (_) {});

  Future<Outcome<void>> askForPasswordReset(String email) => write(
    _ref,
    (api) => api.session.requestPasswordReset(body: PasswordResetRequest(email: email)),
    after: (_) {},
  );
}
