import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import 'item_screen.dart';
import 'items/list_keys.dart';
import 'label/label_screen.dart';
import 'lists_screen.dart';
import 'place_screen.dart';
import 'scan/scan_camera.dart';
import 'scan/scan_screen.dart';
import 'things_screen.dart';

/// Places and items. Only a member sees them. A fixed address stands before the one with a name in its place.
///
/// Another item or place is another screen: its key makes sure that nothing of the one before stays.
List<RouteBase> get thingsRoutes => [
  screenRoute('/things', (context, state) => const ThingsScreen()),
  screenRoute('/things/items/new', (context, state) => ItemScreen(placeId: state.uri.queryParameters['place'])),
  screenRoute('/things/items/:itemId', (context, state) {
    final itemId = state.pathParameters['itemId']!;
    return ItemScreen(key: ValueKey(itemId), itemId: itemId);
  }),
  screenRoute('/things/lists', (context, state) => ListsScreen(tab: ListTab.of(state.uri))),
  if (canScan) screenRoute(scanPath, (context, state) => const ScanScreen()),
  screenRoute('/things/:placeId', (context, state) {
    final placeId = state.pathParameters['placeId']!;
    return PlaceScreen(key: ValueKey(placeId), placeId: placeId);
  }),
  screenRoute('/things/:placeId/label', (context, state) {
    final placeId = state.pathParameters['placeId']!;
    return LabelScreen(key: ValueKey(placeId), placeId: placeId);
  }),
];
