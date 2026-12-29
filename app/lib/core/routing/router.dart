import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/auth/routes.dart';
import '../../features/components_sheet/routes.dart';
import '../../features/house/routes.dart';
import '../../features/me/routes.dart';
import '../../features/tasks/routes.dart';
import '../../features/things/routes.dart';
import '../../shell/not_found_screen.dart';
import '../build_flags.dart';
import '../device/device.dart';
import '../session/session.dart';
import 'gates.dart';

part 'router.g.dart';

/// The app's routes: the lists of the features, joined. A feature declares its own routes in its `routes.dart`.
@Riverpod(keepAlive: true)
GoRouter router(Ref ref) {
  final router = GoRouter(
    initialLocation: opensOnComponentSheet ? componentsPath : '/',
    initialExtra: ref.read(openedWithProvider),
    redirect: opensOnComponentSheet ? null : requireHousehold,
    routes: [
      GoRoute(path: '/', redirect: (context, state) => opensOnComponentSheet ? componentsPath : '/now'),
      if (hasComponentSheet) ...componentsSheetRoutes,
      if (!opensOnComponentSheet) ...[
        ...authRoutes,
        // Each screen draws the frame with the menu itself, as a `ShellPage` (shell/shell_page.dart).
        ShellRoute(
          redirect: requireMember,
          pageBuilder: (context, state, child) => NoTransitionPage(
            key: state.pageKey,
            child: SessionGate(child: child),
          ),
          routes: [...tasksRoutes, ...thingsRoutes, ...houseRoutes, ...meRoutes],
        ),
      ],
    ],
    // An unknown address. Not `errorBuilder`: the change to that page would slide.
    errorPageBuilder: (context, state) => NoTransitionPage(
      key: state.pageKey,
      child: NotFoundScreen(address: state.uri),
    ),
  );
  ref.onDispose(router.dispose);
  // The redirects run again when somebody signs in or a session ends. The new address takes the place of the old one in
  // the browser's history: "Back" would lead to a page that redirects at once. The build that opens on the component
  // sheet asks no server, so it has no session either.
  if (!opensOnComponentSheet) {
    ref.listen(sessionProvider.select((session) => (session.runtimeType, session is SignedIn ? session.epoch : null)), (
      before,
      _,
    ) {
      if (before?.$2 != null) _closeDialogs(router.routerDelegate.navigatorKey.currentState);
      final context = router.routerDelegate.navigatorKey.currentContext;
      if (context == null) return router.refresh();
      Router.neglect(context, router.refresh);
    });
  }
  return router;
}

/// A dialog of the last member stands above the pages, so it does not go with them.
void _closeDialogs(NavigatorState? navigator) {
  while (navigator != null) {
    Route<Object?>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    final dialog = top;
    if (dialog == null || dialog.settings is Page) return;
    navigator.removeRoute(dialog);
  }
}
