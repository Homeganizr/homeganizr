import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/api.dart';
import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/places.dart';
import '../../../core/query/write.dart';
import '../../../core/session/session.dart';

part 'place_writes.g.dart';

/// The writes about places. After each, whatever its outcome, the places are read again.
class PlaceWrites {
  PlaceWrites(this._ref);

  final Ref _ref;

  Future<Outcome<Place>> add(String name, {required String parentId}) => write(
    _ref,
    (api) => api.places.createPlace(
      body: CreatePlaceRequest(parentId: parentId, name: PlaceName(name)),
    ),
    after: (_) => _reread(),
  );

  Future<Outcome<Place>> rename(String placeId, String name) => write(
    _ref,
    (api) => api.places.renamePlace(
      placeId: placeId,
      body: RenamePlaceRequest(name: PlaceName(name)),
    ),
    after: (_) => _reread(),
    shown: [
      _ref.read(placeChangesProvider.notifier).lay(
        ('name', placeId),
        (places) =>
            PlaceTree([for (final place in places.all) place.id == placeId ? place.copyWith(name: name) : place]),
      ),
    ],
  );

  Future<Outcome<Place>> move(String placeId, {required String parentId}) => write(
    _ref,
    (api) => api.places.movePlace(
      placeId: placeId,
      body: MovePlaceRequest(parentId: parentId),
    ),
    after: (_) => _reread(),
  );

  /// What the place holds moves up to the place above it.
  Future<Outcome<void>> delete(String placeId) =>
      writeDelete(_ref, (api) => api.places.deletePlace(placeId: placeId), after: _reread);

  /// Only the queue of `placeOrdersProvider` calls it, which has [laid] the order over the places.
  Future<Outcome<void>> reorder(String parentId, List<String> ids, {required LaidChange<PlaceTree> laid}) {
    final body = ReorderPlacesRequest(placeIds: ids);
    return write<void>(
      _ref,
      // A browser refuses to send more than 64 kB past the end of a page.
      (api) => ids.length > 1000
          ? api.places.reorderPlaces(placeId: parentId, body: body)
          : sendAtOnce(_ref, 'PUT', '/api/v1/places/${Uri.encodeComponent(parentId)}/order', body: body),
      after: (_) => _reread(),
      shown: [laid],
    );
  }

  void _reread() => _ref.read(householdPlacesProvider.notifier).reread();
}

@Riverpod(keepAlive: true)
PlaceWrites placeWrites(Ref ref) => PlaceWrites(ref);

/// The orders and names that are on screen before the server has answered. Lay them over `householdPlacesProvider`.
@Riverpod(keepAlive: true)
class PlaceChanges extends _$PlaceChanges with Changes<PlaceTree> {
  @override
  List<LaidChange<PlaceTree>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}
