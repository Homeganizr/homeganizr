import 'package:go_router/go_router.dart';

import '../../core/routing/gates.dart';
import '../../core/routing/placeholder.dart';
import '../../core/routing/screen_route.dart';
import 'sign_in_screen.dart';

/// The screens for a person who is not signed in.
List<RouteBase> get authRoutes => [
  screenRoute(
    '/signin',
    (context, state) => const SessionGate(member: false, child: SignInScreen()),
    redirect: redirectIfMember,
  ),
  screenRoute(
    '/create',
    (context, state) => const SessionGate(member: false, child: PlaceholderPage('/create')),
    redirect: redirectIfMember,
  ),
  screenRoute('/forgot-password', (context, state) => const PlaceholderPage('/forgot-password')),
  // The pages that a link in an email opens, with a secret after "#". Never log it, store it or put it in a request
  // address. In the browser it does not reach the router at all, and it leaves the address at start.
  //
  // Cluster 2 reads it, once, before the app starts. See app/README.md, "Links from an email".
  for (final path in ['/confirm', '/join', '/reset-password'])
    screenRoute(
      path,
      (context, state) => PlaceholderPage(path),
      redirect: (context, state) => state.uri.hasFragment ? state.uri.removeFragment().toString() : null,
    ),
];
