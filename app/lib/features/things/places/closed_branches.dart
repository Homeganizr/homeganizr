import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/session/session.dart';

part 'closed_branches.g.dart';

/// The places whose inside is folded away in the tree. They stay folded until the session ends or the page is loaded
/// again.
@Riverpod(keepAlive: true)
class ClosedBranches extends _$ClosedBranches {
  @override
  Set<String> build() {
    ref.watch(sessionNumberProvider);
    return const {};
  }

  void toggle(String placeId) => state = state.contains(placeId) ? state.difference({placeId}) : {...state, placeId};
}
