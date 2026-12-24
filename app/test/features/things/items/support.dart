/// The app with only the items section and the two lists, so that a test does not depend on the other screens of Things.
library;

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/device/device.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/routing/screen_route.dart';
import 'package:homeganizr/features/things/items/items_section.dart';
import 'package:homeganizr/features/things/items/list_keys.dart';
import 'package:homeganizr/features/things/lists_screen.dart';
import 'package:homeganizr/shell/shell.dart';

import '../../support.dart';

export '../../support.dart';

Widget _elsewhere(BuildContext context, GoRouterState state) => ShellPage(
  child: ScreenHeading(title: state.uri.path, child: Text('at ${state.uri}')),
);

/// [zone]: how far the household is ahead of UTC, or null when this device does not know its time zone.
void itemsTest(
  String name,
  Future<void> Function(Core core) body, {
  Size size = computer,
  bool addOnPhoneOnly = false,
  Duration? zone = Duration.zero,
  List<Override> overrides = const [],
}) => coreTest(
  name,
  (core) async {
    core.tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(core.tester.view.reset);
    await body(core);
    await core.tester.pumpWidget(const SizedBox());
    await core.wait();
  },
  overrides: [
    ...overrides,
    zoneOffsetProvider.overrideWithValue((_, _) => zone),
    routerProvider.overrideWith((ref) {
      final router = GoRouter(
        initialLocation: '/now',
        routes: [
          screenRoute('/now', _elsewhere),
          screenRoute('/things/lists', (context, state) => ListsScreen(tab: ListTab.of(state.uri))),
          screenRoute('/things/items/:itemId', _elsewhere),
          screenRoute(
            '/things/:placeId',
            (context, state) => ShellPage(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ShellHead('Garage'),
                  ItemsSection(
                    placeId: state.pathParameters['placeId']!,
                    title: 'Things here',
                    emptyTitle: 'Nothing here yet',
                    emptyText: 'Add a thing.',
                    mark: state.uri.queryParameters['mark'],
                    addOnPhoneOnly: addOnPhoneOnly,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
      ref.onDispose(router.dispose);
      return router;
    }),
  ],
);

bool isFocused(Core core, String id) =>
    core.tester.getSemantics(byId(id)).flagsCollection.isFocused.toBoolOrNull() ?? false;

/// Goes to the control [id] with the Tab key.
Future<void> tabTo(Core core, String id) async {
  for (var stops = 0; stops < 40; stops++) {
    if (isFocused(core, id)) return;
    await core.tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await core.wait();
  }
  fail('the Tab key does not reach $id');
}

extension AnswerAll on Held {
  /// Answers every request that waits: the first live connection makes a screen read once more.
  void answerAll(ResponseBody Function() body) {
    while (waiting > 0) {
      answer(body());
    }
  }
}
