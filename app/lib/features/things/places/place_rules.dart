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

/// The order after a drop, or null when it changes nothing.
///
/// The direction comes from the order that the member saw during the drag ([seen]): a place dragged down goes after the
/// one it was dropped on, and one dragged up goes before it. That is done to the list as it is now ([latest]). A place
/// that is gone has nowhere to go.
List<String>? dropOrder(List<String> seen, List<String> latest, String moved, String target) {
  final from = seen.indexOf(moved);
  final to = seen.indexOf(target);
  if (from < 0 || to < 0 || moved == target) return null;
  if (!latest.contains(moved) || !latest.contains(target)) return null;
  final next = latest.where((id) => id != moved).toList();
  next.insert(next.indexOf(target) + (to > from ? 1 : 0), moved);
  return next.indexOf(moved) == latest.indexOf(moved) ? null : next;
}
