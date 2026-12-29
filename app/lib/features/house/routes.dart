import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import 'house_screen.dart';

/// The panels that were on House and are on Me now. An old address of one leads there.
const _onMe = {'language', 'time-format', 'agents', 'devices', 'notifications'};

/// The household. Only a member sees it.
List<RouteBase> get houseRoutes => [
  screenRoute(
    '/house',
    (context, state) => const HouseScreen(),
    redirect: (context, state) => _onMe.contains(state.uri.fragment) ? '/me#${state.uri.fragment}' : null,
  ),
];
