import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/place_tree.dart';

/// The most characters in the name of a place.
const placeNameLimit = 40;

/// Whether the server takes a name of this length. It counts characters, and not what a field counts: an emoji is one.
bool fitsPlaceName(String typed) {
  final length = cleanPlaceName(typed).runes.length;
  return length > 0 && length <= placeNameLimit;
}

/// The place inside [id] that would meet its own name one level up if [id] was deleted.
Place? clashOnDelete(PlaceTree places, String id) {
  final parent = places.find(id)?.parentId;
  if (parent == null) return null;
  final beside = places.childrenOf(parent).where((place) => place.id != id).toList();
  return places.childrenOf(id).where((child) => beside.any((other) => sameName(other.name, child.name))).firstOrNull;
}

/// The tree with the places inside [parent] in the order of [ids]. A place that [ids] does not name goes last.
PlaceTree withOrder(PlaceTree places, String parent, List<String> ids) {
  final rank = {for (final (at, id) in ids.indexed) id: at};
  Iterable<Place> walk(Place place) sync* {
    yield place;
    final inside = places.childrenOf(place.id);
    final ordered = place.id != parent
        ? inside
        : [
            ...inside.where((child) => rank.containsKey(child.id)).toList()
              ..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!)),
            ...inside.where((child) => !rank.containsKey(child.id)),
          ];
    for (final child in ordered) {
      yield* walk(child);
    }
  }

  final home = places.home;
  return home == null ? places : PlaceTree([...walk(home)]);
}
