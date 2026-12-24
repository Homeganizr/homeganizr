/// The app with only the screens under test, so that a test does not depend on the other screens of Things.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/routing/screen_route.dart';
import 'package:homeganizr/features/things/find/find.dart';
import 'package:homeganizr/features/things/item_screen.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';
import 'package:homeganizr/shell/shell.dart';

import '../../support.dart';

const house = [
  {'id': 'home', 'name': 'Home'},
  {'id': 'kitchen', 'name': 'Kitchen', 'parent_id': 'home'},
  {'id': 'garage', 'name': 'Garage', 'parent_id': 'home'},
];

/// What each other address shows: where it is.
Widget _somewhere(BuildContext context, GoRouterState state) => ShellPage(
  child: ScreenHeading(title: state.uri.path, child: Text('at ${state.uri}')),
);

void thingsTest(String name, Future<void> Function(Core core) body, {Size size = computer, PictureDevice? pictures}) =>
    coreTest(
      name,
      (core) async {
        core.tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(core.tester.view.reset);
        core.server.handlers['GET /api/v1/places'] = (_) => json(200, house);
        await body(core);
        await core.tester.pumpWidget(const SizedBox());
        await core.wait();
      },
      overrides: [
        if (pictures != null) pictureDeviceProvider.overrideWithValue(pictures),
        routerProvider.overrideWith((ref) {
          final router = GoRouter(
            initialLocation: '/now',
            routes: [
              screenRoute('/now', _somewhere),
              screenRoute(
                '/things',
                (context, state) => const ShellPage(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ShellHead('Things'),
                      Find(child: Text('The house')),
                    ],
                  ),
                ),
              ),
              screenRoute(
                '/things/items/new',
                (context, state) => ItemScreen(placeId: state.uri.queryParameters['place']),
              ),
              screenRoute('/things/items/:itemId', (context, state) {
                final itemId = state.pathParameters['itemId']!;
                return ItemScreen(key: ValueKey(itemId), itemId: itemId);
              }),
              screenRoute('/things/:placeId', _somewhere),
            ],
          );
          ref.onDispose(router.dispose);
          return router;
        }),
      ],
    );
