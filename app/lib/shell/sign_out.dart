import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/session/session.dart';
import '../core/session/session_epoch.dart';

part 'sign_out.g.dart';

enum SignOutState {
  idle,

  /// The jobs before the request, or the request, are on their way.
  leaving,

  /// The member is still signed in and should be told.
  failed,
}

/// The "Sign out" keys share it: they are busy together, and one note tells of a failure.
@Riverpod(keepAlive: true)
class SignOut extends _$SignOut {
  @override
  SignOutState build() {
    // Another session starts without what the last one left here.
    ref.watch(sessionNumberProvider);
    return SignOutState.idle;
  }

  /// One press, one request: nothing happens while one is on its way.
  Future<void> press() async {
    if (state == SignOutState.leaving) return;
    final sameSession = ref.read(sessionEpochProvider).mark();
    state = SignOutState.leaving;
    try {
      await ref.read(sessionProvider.notifier).signOut();
      if (ref.mounted && sameSession()) state = SignOutState.idle;
    } on Object {
      if (ref.mounted && sameSession()) state = SignOutState.failed;
    }
  }
}
