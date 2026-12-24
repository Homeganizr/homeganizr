import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The route of one screen. Screens change at once, without a slide, as in the React app. Use this for every screen: two
/// pages that overlap during a slide would both hold the frame with the menu.
GoRoute screenRoute(
  String path,
  Widget Function(BuildContext context, GoRouterState state) builder, {
  GoRouterRedirect? redirect,
}) => GoRoute(
  path: path,
  redirect: redirect,
  pageBuilder: (context, state) => NoTransitionPage(key: state.pageKey, child: builder(context, state)),
);
