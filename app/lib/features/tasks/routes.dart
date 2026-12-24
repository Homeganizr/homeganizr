import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import '../../shell/shell.dart';
import 'now_screen.dart';

/// Now, Upcoming, All tasks and the editor. Only a member sees them. `/tasks/new` stands before `/tasks/:taskId`.
List<RouteBase> get tasksRoutes => [
  screenRoute('/now', (context, state) => const NowScreen()),
  screenRoute('/upcoming', (context, state) => ComingScreen(title: (texts) => texts.screensUpcomingTitle)),
  screenRoute('/tasks', (context, state) => ComingScreen(title: (texts) => texts.screensTasksTitle)),
  screenRoute(
    '/tasks/new',
    (context, state) => ComingScreen(title: (texts) => texts.screensEditorNewTitle, inner: true, menuOnPhone: false),
  ),
  screenRoute(
    '/tasks/:taskId',
    (context, state) => ComingScreen(title: (texts) => texts.screensEditorEditTask, inner: true, menuOnPhone: false),
  ),
];
