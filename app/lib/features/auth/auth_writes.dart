import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/write.dart';

part 'auth_writes.g.dart';

@Riverpod(keepAlive: true)
AuthWrites authWrites(Ref ref) => AuthWrites(ref);

/// What a signed-out screen sends without starting a session. The requests that start one go through `Session.enter`.
class AuthWrites {
  AuthWrites(this._ref);
  final Ref _ref;

  Future<Outcome<void>> askForPasswordReset(String email) => write(
    _ref,
    (api) => api.session.requestPasswordReset(body: PasswordResetRequest(email: email)),
    after: (_) {},
  );
}
