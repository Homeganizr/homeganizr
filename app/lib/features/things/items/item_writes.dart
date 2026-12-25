import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/live/live_event.dart';
import '../../../core/query/query_hub.dart';
import '../../../core/query/write.dart';
import 'items_queries.dart';

part 'item_writes.g.dart';

/// The writes about items. After each, whatever its outcome, everything that shows items is read again. Counting has
/// its own queue in `counting.dart`.
class ItemWrites {
  ItemWrites(this._ref);
  final Ref _ref;

  Future<Outcome<Item>> createItem(CreateItemRequest item) =>
      write(_ref, (api) => api.items.createItem(body: item), after: (_) => _reread());

  /// A field that is null in [changes] stays as it is. `noQuantity`, `noMinimum` and `noExpiry` clear one.
  Future<Outcome<Item>> updateItem(String itemId, UpdateItemRequest changes) => write(
    _ref,
    (api) => api.items.updateItem(itemId: itemId, body: changes),
    after: (_) => _reread(),
  );

  Future<Outcome<Item>> moveItem(String itemId, {required String placeId}) => write(
    _ref,
    (api) => api.items.moveItem(
      itemId: itemId,
      body: MoveItemRequest(placeId: placeId),
    ),
    after: (moved) {
      // The answer is the whole item: it shows at once, until the read that follows.
      if (moved != null) _shown(itemId)?.putItem(moved);
      _reread();
    },
  );

  Future<Outcome<void>> deleteItem(String itemId) => writeDelete(
    _ref,
    (api) => api.items.deleteItem(itemId: itemId),
    after: () {
      _shown(itemId)?.deleted();
      _reread();
    },
  );

  /// The query of one item, when a screen shows it.
  OneItem? _shown(String itemId) {
    final own = oneItemProvider(itemId);
    // ignore: deprecated_member_use, the getter that is to replace it is not in this version.
    return _ref.exists(own) ? _ref.read(own.notifier) : null;
  }

  void _reread() => _ref.read(queryHubProvider).event(LiveEvent.items);
}

@Riverpod(keepAlive: true)
ItemWrites itemWrites(Ref ref) => ItemWrites(ref);
