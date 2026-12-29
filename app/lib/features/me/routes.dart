import 'package:go_router/go_router.dart';

import '../../core/routing/screen_route.dart';
import 'me_screen.dart';

/// What belongs to the member alone. `/me#devices` opens the screen at a panel.
List<RouteBase> get meRoutes => [screenRoute('/me', (context, state) => MeScreen(panel: state.uri.fragment))];
