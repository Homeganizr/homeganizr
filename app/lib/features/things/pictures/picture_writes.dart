import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/places.dart';
import '../../../core/live/live_event.dart';
import '../../../core/query/query_hub.dart';
import '../../../core/query/write.dart';
import '../items/items_queries.dart';
import 'pictures.dart';
import 'uploads.dart';

part 'picture_writes.g.dart';

/// The writes about pictures. The answer is on screen as soon as the outcome is there.
class PictureWrites {
  PictureWrites(this._ref);

  final Ref _ref;

  Future<Outcome<Place>> sendPlacePicture(String placeId, PickedPicture picture) => _send(
    _ref.read(uploadsProvider).start(),
    (api, upload) => api.places.setPlacePicture(placeId: placeId, body: picture.bytes, cancelToken: upload.cancel),
    after: _placeIs,
  );

  Future<Outcome<Place>> removePlacePicture(Place place) => write(_ref, (api) async {
    await api.places.removePlacePicture(placeId: place.id);
    return place.copyWith(picture: null);
  }, after: _placeIs);

  /// Sends the picture of a saved item.
  ///
  /// The form of a new item holds its picture until the item has an id, and the send counts from the press on "Save":
  /// signing out waits for the item and then for its picture. So the form calls `uploadsProvider`'s `start()` at the
  /// press, and gives that [upload] here once the item is saved. When the item is not saved, it calls
  /// `upload.end(saved: false)`.
  ///
  /// The form may be gone by then. It reads this object, and `unsentProvider`'s `reporter()`, before its first `await`.
  Future<Outcome<Item>> sendItemPicture(String itemId, PickedPicture picture, {Upload? upload}) => _send(
    upload ?? _ref.read(uploadsProvider).start(),
    (api, upload) => api.items.setItemPicture(itemId: itemId, body: picture.bytes, cancelToken: upload.cancel),
    after: _itemIs,
  );

  Future<Outcome<Item>> removeItemPicture(Item item) => write(_ref, (api) async {
    await api.items.removeItemPicture(itemId: item.id);
    return item.copyWith(picture: null);
  }, after: _itemIs);

  /// [upload] is over as soon as the server has answered. Given up before its turn, it is never sent: not under a
  /// session that has ended, and not under the next one either.
  Future<Outcome<T>> _send<T>(
    Upload upload,
    Future<T> Function(HomeganizrApi api, Upload upload) send, {
    required void Function(T? data) after,
  }) async {
    var saved = false;
    try {
      if (!upload.sameSession()) return Dropped<T>();
      if (upload.stopped) return Refused<T>();
      final outcome = await write(_ref, (api) => send(api, upload), after: after);
      saved = outcome is Done<T>;
      return outcome;
    } finally {
      upload.end(saved: saved);
    }
  }

  /// Another place may have changed too: the answer shows now, and the list is read again.
  void _placeIs(Place? place) {
    final places = _ref.read(householdPlacesProvider.notifier);
    final tree = _ref.read(householdPlacesProvider).data;
    if (place == null || tree == null) return places.reread();
    places.put(PlaceTree([for (final one in tree.all) one.id == place.id ? place : one]));
  }

  void _itemIs(Item? item) {
    if (item != null) _ref.read(oneItemProvider(item.id).notifier).putItem(item, then: false);
    _ref.read(queryHubProvider).event(LiveEvent.items);
  }
}

@Riverpod(keepAlive: true)
PictureWrites pictureWrites(Ref ref) => PictureWrites(ref);
