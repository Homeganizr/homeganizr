import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/session/session.dart';

part 'sign_out.g.dart';

enum SignOutState {
  idle,

  /// The request is on its way.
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
    ref.watch(sessionProvider.select((session) => session is SignedIn ? session.epoch : null));
    return SignOutState.idle;
  }

  /// One press, one request: nothing happens while one is on its way.
  Future<void> press() async {
    if (state == SignOutState.leaving) return;
    state = SignOutState.leaving;
    try {
      await ref.read(sessionProvider.notifier).signOut();
      if (ref.mounted) state = SignOutState.idle;
    } on Object {
      if (ref.mounted) state = SignOutState.failed;
    }
  }
}
