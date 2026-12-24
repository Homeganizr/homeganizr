import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/device/page_leaving.dart';
import '../../../core/household/places.dart';
import '../../../core/query/write.dart';
import '../../../core/session/session.dart';
import '../../../core/session/session_epoch.dart';
import 'place_rules.dart';
import 'place_writes.dart';

part 'place_orders.g.dart';

/// Why an order was not saved.
enum OrderProblem {
  /// Somebody else added, moved or deleted a place meanwhile.
  placesChanged,
  failed,
}

/// The new orders of places, on their way to the server. A new order is on screen at once. It is sent when the member
/// has stopped moving places for [quiet], so that a held arrow key is one request. One request at a time: the moves made
/// meanwhile become one next request.
///
/// The queue belongs to the session and not to a screen. The state is why the last order was not saved, until the next
/// move.
@Riverpod(keepAlive: true)
class PlaceOrders extends _$PlaceOrders {
  static const quiet = Duration(milliseconds: 300);

  /// The latest order of each parent that is not sent yet, in the order of the first moves.
  final _waiting = <String, ({List<String> ids, LaidChange<PlaceTree> laid})>{};
  Timer? _pause;
  Future<bool>? _sending;
  late bool Function() _sameSession;

  @override
  OrderProblem? build() {
    ref.watch(sessionProvider.select((session) => session is SignedIn ? session.epoch : null));
    _sameSession = ref.read(sessionEpochProvider).mark();
    // What the session before left. Its changes are not on screen any more.
    _waiting.clear();
    _pause = null;
    _sending = null;
    ref
      ..onDispose(() => _pause?.cancel())
      ..onDispose(ref.read(pageLeavingProvider)(() => unawaited(flush())));
    return null;
  }

  /// Puts the places inside [parentId] in the order of [ids], which names them all.
  void order(String parentId, List<String> ids) {
    state = null;
    final laid = ref.read(placeChangesProvider.notifier).lay((
      'order',
      parentId,
    ), (places) => withOrder(places, parentId, ids));
    // The order that this one replaces is never sent.
    _waiting[parentId]?.laid.takeBack();
    _waiting[parentId] = (ids: ids, laid: laid);
    _pause?.cancel();
    _pause = Timer(quiet, () => unawaited(flush()));
  }

  /// Sends now what waits, after the request that is on its way. Answers whether everything is saved. When the session
  /// has changed it sends nothing.
  Future<bool> flush() {
    _pause?.cancel();
    _pause = null;
    if (!ref.mounted || !_sameSession()) return Future.value(false);
    if (_sending case final sending?) return sending;
    return _waiting.isEmpty ? Future.value(true) : _sending = _send();
  }

  Future<bool> _send() async {
    final sameSession = _sameSession;
    // A move starts the pause again, and its order waits for the end of it.
    while (_waiting.isNotEmpty && _pause == null) {
      final parentId = _waiting.keys.first;
      final (:ids, :laid) = _waiting.remove(parentId)!;
      final outcome = await ref.read(placeWritesProvider).reorder(parentId, ids, laid: laid);
      if (!ref.mounted || !sameSession()) return false;
      switch (outcome) {
        case Done():
          break;
        case Dropped():
          _sending = null;
          return false;
        case Refused(:final code):
          _sending = null;
          // What was moved after it was moved in a list that the server does not have.
          _dropWaiting();
          state = code == 'places_changed' ? OrderProblem.placesChanged : OrderProblem.failed;
          return false;
      }
    }
    _sending = null;
    return _waiting.isEmpty;
  }

  void _dropWaiting() {
    _pause?.cancel();
    _pause = null;
    final waiting = [..._waiting.values];
    _waiting.clear();
    for (final order in waiting) {
      order.laid.takeBack();
    }
  }
}
