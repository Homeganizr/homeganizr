import 'dart:math' as math;

import '../api/gen/homeganizr_api.dart';
import '../format/compose.dart';

/// The most places a path may hold, Home included.
const pathLimit = 10;

/// A place name as the server keeps it: trimmed, and each accent joined to its letter.
String cleanPlaceName(String typed) => compose(typed.trim());

/// Two places of one parent cannot have the same name, ignoring case.
bool sameName(String a, String b) => cleanPlaceName(a).toLowerCase() == cleanPlaceName(b).toLowerCase();

/// A path in one line, from Home down: "Home › Garage › Shelf". Give it the names of a path of any kind.
String pathText(Iterable<String> names) => names.join(' › ');

/// The list of places as the server gives it: Home first, then each place followed by everything inside it.
class PlaceTree {
  PlaceTree(this.all) {
    for (final place in all) {
      _byId[place.id] = place;
      (_children[place.parentId] ??= []).add(place);
    }
  }

  final List<Place> all;
  final _byId = <String, Place>{};
  final _children = <String?, List<Place>>{};

  /// The one place that no other place holds.
  Place? get home => _children[null]?.firstOrNull;

  Place? find(String id) => _byId[id];

  /// The places directly inside a place, in the household's order.
  List<Place> childrenOf(String id) => _children[id] ?? const [];

  /// A room is a place directly under Home.
  List<Place> get rooms => switch (home) {
    final home? => childrenOf(home.id),
    null => const [],
  };

  /// The way from Home down to a place, both included. Empty when there is no such place.
  List<Place> pathTo(String id) {
    final path = <Place>[];
    for (var at = _byId[id]; at != null && path.length < all.length; at = _byId[at.parentId]) {
      path.insert(0, at);
    }
    return path;
  }

  /// The room that holds a place: the place itself for a room, null for Home.
  Place? roomOf(String id) => pathTo(id).elementAtOrNull(1);

  /// How many places the longest path inside a place holds, the place itself included.
  int heightOf(String id) => _height(id, all.length);

  int _height(String id, int left) =>
      left <= 0 ? 0 : 1 + childrenOf(id).fold(0, (most, child) => math.max(most, _height(child.id, left - 1)));
}
