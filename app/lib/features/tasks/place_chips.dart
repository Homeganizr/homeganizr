import '../../core/api/gen/homeganizr_api.dart';
import '../../design/design.dart';

/// How many places a row names.
const _named = 2;

/// The places of a task on its row, in their order: the first ones by name, then "+3" for the others. A screen reader
/// says the names of those too.
List<ArcadeChip> placeChips(List<TaskPlace> places) {
  // "+1" would take the room of the name that it stands for.
  final shown = places.length <= _named + 1 ? places.length : _named;
  final others = places.skip(shown);
  return [
    for (final place in places.take(shown)) ArcadeChip.place(place.name),
    if (others.isNotEmpty) ArcadeChip.more(others.length, names: others.map((place) => place.name).join(', ')),
  ];
}
