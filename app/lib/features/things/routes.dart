import 'package:go_router/go_router.dart';

import '../../core/routing/placeholder.dart';
import '../../core/routing/screen_route.dart';

/// Places and items. Only a member sees them. A fixed address stands before the one with a name in its place.
List<RouteBase> get thingsRoutes => [
  for (final path in [
    '/things',
    '/things/items/:itemId',
    '/things/lists',
    '/things/:placeId',
    '/things/:placeId/label',
  ])
    screenRoute(path, (context, state) => PlaceholderPage(state.uri.path)),
];
