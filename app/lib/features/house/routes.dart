import 'package:go_router/go_router.dart';

import '../../core/routing/placeholder.dart';
import '../../core/routing/screen_route.dart';

/// The household and the member. Only a member sees it.
List<RouteBase> get houseRoutes => [
  for (final path in ['/house']) screenRoute(path, (context, state) => PlaceholderPage(state.uri.path)),
];
