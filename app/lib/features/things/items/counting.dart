import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/api.dart';
import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/device/window.dart';
import '../../../core/live/live_event.dart';
import '../../../core/query/answer.dart';
import '../../../core/query/query_hub.dart';
import '../../../core/query/write.dart';
import '../../../core/session/before_sign_out.dart';
import '../../../core/session/not_saved.dart';
import '../../../core/session/session.dart';
import '../../../core/session/session_epoch.dart';

part 'counting.g.dart';

/// An item is counted from 0 to this.
const quantityLimit = 9999;

/// A run of presses is sent this long after its last press.
const countQuiet = Duration(milliseconds: 700);

/// A change that is not answered by then is given up: the presses behind it must not wait for ever.
const countPatience = Duration(seconds: 15);

int _clamp(int quantity) => quantity.clamp(0, quantityLimit);

/// The counts of this window that no read has caught up with, laid over the quantity of an item.
///
/// - What is **not sent yet** is an addition to what the reads bring, so the counts of others show between two presses.
/// - What is **on its way** is a whole number. A read that lands now may hold it already, and would count it twice.
@Riverpod(keepAlive: true)
class ItemCounts extends _$ItemCounts with Changes<int> {
  @override
  List<LaidChange<int>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}

/// Names a change of [ItemCounts]: its item, and which of its requests. [_waiting] is what is not sent yet.
typedef _Key = ({String itemId, int request});

const _waiting = -1;

/// The quantity to show for an item that the read [readNumber] brought. Null for an item that is not counted.
int? shownQuantity(List<LaidChange<int>> counts, String itemId, int? quantity, {required int readNumber}) =>
    Answer<int>(data: quantity, readNumber: readNumber).withChanges([
      for (final laid in counts)
        if (laid.key case (itemId: final id, request: int _) when id == itemId) laid,
    ]).data;

enum CountRefusal { range, notCounted, gone, failed }

/// A count that was refused, or that may not have been saved.
@immutable
class CountProblem {
  const CountProblem(this.name, this.reason);

  final String name;
  final CountRefusal reason;
}

/// The presses of one item.
class _Run {
  _Run(this.itemId, this.same);

  final String itemId;

  /// Whether the session is still the one of the presses.
  final bool Function() same;

  String name = '';

  /// Added up, not sent yet.
  int pending = 0;
  LaidChange<int>? laid;

  /// What the last draw laid [pending] over.
  int under = 0;
  Timer? timer;

  /// The key is held down: the run goes on.
  bool held = false;

  /// The member left the screen: what is pending goes as soon as nothing is on its way.
  bool urgent = false;

  /// The requests on their way, each telling at its end whether it was saved.
  final out = <int, Future<bool>>{};

  bool get isIdle => pending == 0 && out.isEmpty;

  void forget() {
    timer?.cancel();
    timer = null;
    pending = 0;
    laid?.takeBack();
    laid = null;
  }
}

/// Counting by hand. The presses of a run, or of a held key, are added up and sent as one change. One request for each
/// item is on its way at a time, except when the window is left or the member signs out: there may be no later.
///
/// The queue belongs to the session, not to a screen: a run is sent when the member leaves the screen, and its answer
/// is still heard. Nothing is sent once the session has ended. A change that fails drops the presses behind it, and is
/// never sent again. The state is the last failure, for `CountNote`.
@Riverpod(keepAlive: true)
class Counting extends _$Counting {
  final _runs = <String, _Run>{};

  /// The failure has not been on screen yet.
  bool _unseen = false;

  @override
  CountProblem? build() {
    ref.watch(sessionNumberProvider);
    final stopWatching = ref.watch(watchWindowProvider)(_sendAllNow);
    final removeJob = ref.watch(signOutJobsProvider).add(_CountsJob(this));
    ref.onDispose(() {
      stopWatching();
      removeJob();
      for (final run in _runs.values) {
        run.timer?.cancel();
      }
      _runs.clear();
    });
    _unseen = false;
    return null;
  }

  /// False once the app itself is going away.
  bool get isOpen => ref.mounted;

  bool get _isSigningOut => ref.read(sessionProvider.notifier).isSigningOut;

  /// Counts one press on an item that shows [quantity]. Gives the new quantity, or null when nothing is
  /// counted: past 0 or 9999, or when the request that ends the session is on its way.
  int? press(String itemId, {required String name, required int quantity, required int by}) {
    if (_isSigningOut) return null;
    var run = _runs[itemId];
    if (run == null || !run.same()) {
      run?.timer?.cancel();
      run = _runs[itemId] = _Run(itemId, ref.read(sessionEpochProvider).mark());
    }
    // Two presses can come before the next frame shows the first one.
    if (run.pending == 0) run.under = quantity;
    final next = _clamp(run.under + run.pending) + by;
    if (next < 0 || next > quantityLimit) return null;
    run
      ..name = name
      ..urgent = false
      ..pending += by;
    _lay(run);
    _arm(run);
    if (state != null) state = null;
    return next;
  }

  /// A key held down repeats its press. The run ends when it is released.
  void hold(String itemId, {required bool held}) {
    final run = _runs[itemId];
    if (run == null || run.held == held) return;
    run.held = held;
    _arm(run);
  }

  /// The member left the screen: every run is sent now, or right after the request on its way.
  void leave() {
    for (final run in _runs.values) {
      run
        ..held = false
        ..urgent = true;
      if (run.out.isEmpty) _send(run);
    }
  }

  /// Sends what is pending for an item, and ends when nothing of it is on its way, so that a quantity typed afterwards
  /// is not counted on top of. False when a change was not confirmed.
  Future<bool> flushItem(String itemId) async {
    final run = _runs[itemId];
    if (run == null) return true;
    var saved = true;
    while (run.same() && !run.isIdle) {
      run
        ..held = false
        ..urgent = true;
      if (run.out.isEmpty) _send(run);
      for (final request in [...run.out.values]) {
        saved = await request && saved;
      }
    }
    return saved && run.isIdle;
  }

  bool get _isLost => _unseen && state != null;

  /// Sends all that is pending at once and waits for the answers. Null when there is nothing to wait for.
  Future<bool>? _sendAndWait() {
    final busy = [
      for (final run in _runs.values)
        if (!run.isIdle) run.itemId,
    ];
    if (busy.isEmpty) return null;
    _sendAllNow();
    return Future.wait(busy.map(flushItem)).then((saved) => saved.every((one) => one));
  }

  /// [problem] is on screen.
  void saw(CountProblem problem) {
    if (identical(problem, state)) _unseen = false;
  }

  /// Who saw [problem] has left.
  void dismiss(CountProblem problem) {
    if (identical(problem, state)) state = null;
  }

  void _lay(_Run run) {
    run.laid?.takeBack();
    final _Key key = (itemId: run.itemId, request: _waiting);
    run.laid = ref.read(itemCountsProvider.notifier).lay(key, (quantity) {
      run.under = quantity;
      return _clamp(quantity + run.pending);
    });
  }

  void _arm(_Run run) {
    run.timer?.cancel();
    run.timer = run.held
        ? null
        : Timer(countQuiet, () {
            run.timer = null;
            if (run.out.isEmpty) _send(run);
          });
  }

  /// Beside the requests on their way.
  void _sendAllNow() => _runs.values.forEach(_send);

  void _send(_Run run) {
    if (run.pending == 0 || !run.same()) return run.forget();
    if (_isSigningOut) {
      ref.read(notSavedProvider.notifier).add(NotSaved.count);
      return run.forget();
    }
    final delta = run.pending;
    final whole = _clamp(run.under + delta);
    run.forget();
    var request = 0;
    while (run.out.containsKey(request)) {
      request += 1;
    }
    final _Key key = (itemId: run.itemId, request: request);
    final laid = ref.read(itemCountsProvider.notifier).lay(key, (_) => whole);
    run.out[request] = _post(run, request, delta, laid);
  }

  Future<bool> _post(_Run run, int request, int delta, LaidChange<int> laid) async {
    final limit = CancelToken();
    final timer = Timer(countPatience, limit.cancel);
    // It goes before the first pause: a page that closes runs nothing later.
    final outcome = await write(
      ref,
      (_) async => Item.fromJson(
        await sendAtOnce(
          ref,
          'POST',
          '/api/v1/items/${Uri.encodeComponent(run.itemId)}/quantity-changes',
          body: ChangeItemQuantityRequest(delta: delta),
          cancelToken: limit,
        ) as Map<String, Object?>,
      ),
      after: (_) => ref.read(queryHubProvider).event(LiveEvent.items),
      shown: [laid],
    );
    timer.cancel();
    unawaited(run.out.remove(request));
    if (!ref.mounted || !run.same()) return false;
    if (outcome is Refused<Item>) {
      // What was pressed since was counted from a number that is wrong.
      run.forget();
      _unseen = true;
      state = CountProblem(run.name, switch (outcome.code) {
        'quantity_out_of_range' => CountRefusal.range,
        'no_quantity' => CountRefusal.notCounted,
        'item_not_found' => CountRefusal.gone,
        _ => CountRefusal.failed,
      });
    }
    if (run.out.isEmpty && (run.urgent || (run.timer == null && !run.held))) _send(run);
    return outcome is Done<Item>;
  }
}

/// A sign-out sends the counts that wait, and the sign-in screen says when one was possibly not saved.
class _CountsJob extends BeforeSignOut {
  _CountsJob(this._counting);
  final Counting _counting;

  @override
  NotSaved get kind => NotSaved.count;

  @override
  bool get lost => _counting._isLost;

  @override
  Future<bool>? send() => _counting._sendAndWait();
}
