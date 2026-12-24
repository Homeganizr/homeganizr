import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'session_epoch.g.dart';

/// The number of the session that is open now. It goes up each time somebody signs in and each time a session ends, so
/// that an answer that belongs to an ended session can be told apart.
class SessionEpoch {
  int _number = 0;

  int get number => _number;

  /// Only the session calls this, and a change of server.
  void next() => _number += 1;

  /// Told when a request is answered "not signed in", with the epoch in which it was sent. The request was `replaced` when
  /// it carried the session from before "Sign out everywhere else": only a phone can tell. The session sets it.
  void Function(int sentIn, {required bool replaced})? onNotSignedIn;

  /// For a write: call this before you send, and ask the function that it returns before you use the answer. It says
  /// whether the session is still the same.
  ///
  /// ```dart
  /// final sameSession = ref.read(sessionEpochProvider).mark();
  /// final saved = await api.tasks.createTask(body: task);
  /// if (!sameSession()) return;
  /// ```
  bool Function() mark() {
    final sentIn = _number;
    return () => _number == sentIn;
  }
}

@Riverpod(keepAlive: true)
SessionEpoch sessionEpoch(Ref ref) => SessionEpoch();
