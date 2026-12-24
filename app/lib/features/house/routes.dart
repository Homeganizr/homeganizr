import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import '../../shell/shell.dart';

/// The household and the member. Only a member sees it.
List<RouteBase> get houseRoutes => [
  screenRoute('/house', (context, state) => ComingScreen(title: (texts) => texts.screensHouseTitle)),
];
