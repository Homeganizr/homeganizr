import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import '../../shell/shell.dart';
import 'editor/editor_screen.dart';
import 'now_screen.dart';

/// Now, Upcoming, All tasks and the editor. Only a member sees them. `/tasks/new` stands before `/tasks/:taskId`.
List<RouteBase> get tasksRoutes => [
  screenRoute('/now', (context, state) => const NowScreen()),
  screenRoute('/upcoming', (context, state) => ComingScreen(title: (texts) => texts.screensUpcomingTitle)),
  screenRoute('/tasks', (context, state) => ComingScreen(title: (texts) => texts.screensTasksTitle)),
  screenRoute(
    '/tasks/new',
    (context, state) => EditorScreen(key: const ValueKey('new'), origin: EditorOrigin.of(state)),
  ),
  screenRoute('/tasks/:taskId', (context, state) {
    final taskId = state.pathParameters['taskId']!;
    return EditorScreen(key: ValueKey(taskId), taskId: taskId, origin: EditorOrigin.of(state));
  }),
];
