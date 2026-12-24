import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import 'house_screen.dart';

/// The household and the member. Only a member sees it.
List<RouteBase> get houseRoutes => [screenRoute('/house', (context, state) => const HouseScreen())];
