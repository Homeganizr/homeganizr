import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../session/session_epoch.dart';
import 'answer.dart';

/// The changes that a screen shows before the server has answered them. They are laid over the data of a query, which
/// stays as the server gave it.
///
/// ```dart
/// @Riverpod(keepAlive: true)
/// class ItemChanges extends _$ItemChanges with Changes<Items> {
///   @override
///   List<LaidChange<Items>> build() {
///     ref.watch(sessionNumberProvider);
///     return const [];
///   }
/// }
///
/// final items = ref.watch(itemsProvider).withChanges(ref.watch(itemChangesProvider));
/// ```
///
/// Keep the provider alive: a change must outlast the screen while its request is on its way.
mixin Changes<T extends Object> on AnyNotifier<List<LaidChange<T>>, List<LaidChange<T>>> {
  /// Lays [change] over the data at once, and gives back what `write` takes in `shown`. Give it to one write: the
  /// next change with this key waits for that write to end. A change that waits to be sent, as a run of presses does,
  /// has no write yet: take it back yourself when its write starts, or when another one takes its place.
  ///
  /// [key] names what is changed. A new change takes the place of the earlier one with the same key, so it must say the
  /// whole of what is now to be seen ("the quantity is 4", not "one more").
  LaidChange<T> lay(Object key, T Function(T data) change) {
    final same = ref.read(sessionEpochProvider).mark();
    final earlier = state.where((laid) => laid.key == key && laid._same()).firstOrNull;
    final laid = LaidChange<T>._(key, change, same, earlier?._end, _onEnd);
    state = [
      for (final other in state)
        if (other != earlier && other._same()) other,
      laid,
    ];
    return laid;
  }

  void _onEnd(LaidChange<T> laid) {
    if (!ref.mounted) return;
    state = [
      for (final other in state)
        if (other != laid || laid._answeredAt != null) other,
    ];
  }
}

/// One change of [Changes]. `write` calls its methods. Only a change that no write was given is taken back by its owner.
final class LaidChange<T extends Object> {
  LaidChange._(this.key, this._change, this._same, this._earlier, this._onEnd);

  final Object key;
  final T Function(T data) _change;
  final bool Function() _same;
  final Completer<void>? _earlier;
  final void Function(LaidChange<T>) _onEnd;
  final _end = Completer<void>();
  int? _answeredAt;

  /// Ends when the earlier change with the same key has had its answer. Null when there is nothing to wait for.
  Future<void>? get turn => _earlier == null || _earlier.isCompleted ? null : _earlier.future;

  /// The server took it. [lastRead] is `QueryHub.lastRead` at this moment: the change stays until a read that started
  /// later has landed.
  void answered(int lastRead) {
    if (_end.isCompleted) return;
    _answeredAt = lastRead;
    _finish();
  }

  /// The server did not take it: it goes at once.
  void takeBack() {
    if (!_end.isCompleted) _finish();
  }

  void _finish() {
    _end.complete();
    _onEnd(this);
  }

  bool _isOver(Answer<Object> answer) {
    final answeredAt = _answeredAt;
    return _same() && (answeredAt == null || answer.readNumber <= answeredAt);
  }
}

extension AnswerWithChanges<T extends Object> on Answer<T> {
  /// This answer as the member is to see it. The changes that a read has caught up with, and those of another session,
  /// are left out.
  Answer<T> withChanges(List<LaidChange<T>> changes) {
    final read = data;
    if (read == null) return this;
    return Answer<T>(
      data: changes.where((laid) => laid._isOver(this)).fold<T>(read, (data, laid) => laid._change(data)),
      readNumber: readNumber,
      failure: failure,
      failedIn: failedIn,
      reading: reading,
    );
  }
}
