import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import '../../shell/shell.dart';

/// Places and items. Only a member sees them. A fixed address stands before the one with a name in its place.
List<RouteBase> get thingsRoutes => [
  screenRoute('/things', (context, state) => ComingScreen(title: (texts) => texts.screensThingsTitle)),
  // The name of the item or of the place is the heading of these two, once the screens read it.
  screenRoute(
    '/things/items/:itemId',
    (context, state) => ComingScreen(title: (texts) => texts.screensThingsTitle, inner: true, menuOnPhone: false),
  ),
  screenRoute('/things/lists', (context, state) => ComingScreen(title: (texts) => texts.listsExpiring, inner: true)),
  screenRoute(
    '/things/:placeId',
    (context, state) => ComingScreen(title: (texts) => texts.screensThingsTitle, inner: true),
  ),
  screenRoute(
    '/things/:placeId/label',
    (context, state) => ComingScreen(title: (texts) => texts.labelTitle, inner: true),
  ),
];
