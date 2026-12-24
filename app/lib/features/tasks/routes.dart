import 'package:go_router/go_router.dart';

import '../../core/routing/placeholder.dart';
import '../../core/routing/screen_route.dart';

/// Now, Upcoming, All tasks and the editor. Only a member sees them. `/tasks/new` stands before `/tasks/:taskId`.
List<RouteBase> get tasksRoutes => [
  for (final path in ['/now', '/upcoming', '/tasks', '/tasks/new', '/tasks/:taskId'])
    screenRoute(path, (context, state) => PlaceholderPage(state.uri.path)),
];
