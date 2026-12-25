import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/session/session.dart';

part 'open_branches.g.dart';

/// The places whose inside is shown in the tree. Every branch starts folded. What a member opens stays open until the
/// session ends or the page is loaded again.
@Riverpod(keepAlive: true)
class OpenBranches extends _$OpenBranches {
  @override
  Set<String> build() {
    ref.watch(sessionNumberProvider);
    return const {};
  }

  void toggle(String placeId) => state = state.contains(placeId) ? state.difference({placeId}) : {...state, placeId};

  /// For the places on the way to one that the member has just added.
  void open(Iterable<String> placeIds) => state = {...state, ...placeIds};
}
