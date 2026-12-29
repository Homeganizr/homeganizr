import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/gates.dart';
import '../../core/routing/screen_route.dart';
import 'links/confirm_email_screen.dart';
import 'links/email_links.dart';
import 'links/forgot_password_screen.dart';
import 'links/link_page.dart';
import 'links/link_screen.dart';
import 'server/server_address_screen.dart';
import 'setup/setup_screen.dart';
import 'sign_in_screen.dart';

/// The screens for a person who is not signed in.
List<RouteBase> get authRoutes => [
  // The page in a browser belongs to its server.
  if (!kIsWeb) screenRoute(serverPath, (context, state) => const ServerAddressScreen(), redirect: redirectIfSettled),
  screenRoute(
    '/signin',
    (context, state) => const SessionGate(member: false, child: SignInScreen()),
    redirect: redirectIfMember,
  ),
  // `requireHousehold` leads here, and away from here once the household exists.
  screenRoute(setupPath, (context, state) => const SessionGate(member: false, child: SetupScreen())),
  screenRoute(
    '/forgot-password',
    (context, state) => const SessionGate(member: false, child: ForgotPasswordScreen()),
    redirect: redirectIfMember,
  ),
  // The pages that a link in an email opens, with a secret after "#". Never log it, store it or put it in a request
  // address. It never reaches the router: links/email_links.dart takes it off the address first. No redirect for a
  // member either: the screen says that the browser is signed in already.
  for (final page in LinkPage.values)
    screenRoute(page.path, (context, state) => LinkScreen(page), redirect: _withoutFragment),
  screenRoute(confirmEmailPath, (context, state) => const ConfirmEmailScreen(), redirect: _withoutFragment),
];

String? _withoutFragment(BuildContext context, GoRouterState state) =>
    state.uri.hasFragment ? state.uri.removeFragment().toString() : null;
