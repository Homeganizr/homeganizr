import 'package:go_router/go_router.dart';

import 'components_screen.dart';

const componentsPath = '/components';

/// A getter, not a list in a variable: a release build without the sheet can then drop the screen.
List<RouteBase> get componentsSheetRoutes => [
  GoRoute(path: componentsPath, builder: (context, state) => const ComponentsScreen()),
];
