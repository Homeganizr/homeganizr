import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'not_saved.g.dart';

/// What a sign-out possibly left unsaved. Never which one, and never whose.
enum NotSaved { count, picture }

/// What the last sign-out of this window possibly left unsaved, for the sign-in screen to say. The next sign-in empties
/// it. It stays empty when another member took over the browser.
@Riverpod(keepAlive: true, name: 'notSavedProvider')
class NotSavedKinds extends _$NotSavedKinds {
  @override
  Set<NotSaved> build() => const {};

  /// For the session, and for a job whose work starts while the sign-out request is on its way.
  void add(NotSaved kind) => state = {...state, kind};

  /// Only the session calls this.
  void clear() {
    if (state.isNotEmpty) state = const {};
  }
}
