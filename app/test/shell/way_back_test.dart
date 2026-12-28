import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/app.dart';
import 'package:homeganizr/core/device/device.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/shell/shell.dart';

import '../features/browser.dart';
import '../features/support.dart';

void main() {
  setUpAll(loadFonts);

  /// A context of the screen that is open.
  BuildContext screen(Core core) => core.tester.element(find.byType(ShellPage));
  EditorOrigin origin(GoRouter router) => EditorOrigin.of(router.state);
  (String, bool, bool) told(GoRouter router) => (origin(router).from, origin(router).upcoming, origin(router).tasks);

  group('what the editor is told', () {
    for (final (address, expected) in [
      ('/now?who=me', ('/now?who=me', false, false)),
      ('/upcoming?who=me', ('/upcoming?who=me', true, false)),
      ('/upcoming/', ('/upcoming', true, false)),
      ('/%75pcoming', ('/upcoming', true, false)),
      ('/tasks?q=mow&sort=az', ('/tasks?q=mow&sort=az', false, true)),
      ('/things/p1', ('/things/p1', false, false)),
      ('/house', ('/house', false, false)),
    ]) {
      screenTest('from $address', (core) async {
        final router = await openApp(core, address, me: member());
        openEditor(screen(core), '/tasks/t1');
        await core.wait();
        expect(addressOf(router), '/tasks/t1');
        expect(told(router), expected);
        returnFromEditor(screen(core), origin(router));
        await core.wait();
        expect(addressOf(router), expected.$1);
      });
    }
  });

  test('an address that is no way back is Now', () {
    for (final extra in [
      null,
      'x',
      <String, Object?>{},
      {'from': 3},
      {'from': 'now'},
      {'from': 'https://elsewhere.example/now'},
      {'from': '//elsewhere.example'},
      {'from': '/tasks/new'},
      {'from': '/tasks/new/'},
      {'from': '/Tasks/NEW?x=1'},
      {'from': '/tasks/5a0e5f1e-0000-4000-8000-000000000001#top'},
    ]) {
      expect(EditorOrigin.read(extra).from, '/now', reason: '$extra');
    }
    for (final from in ['/tasks/?q=mow', '/Tasks?q=mow', '/tasks#top', '/things/p1']) {
      expect(EditorOrigin.read({'from': from}).from, from);
    }
  });

  test('only what the link said makes it Upcoming or All tasks', () {
    final origin = EditorOrigin.read({'from': '/upcoming', 'upcoming': 'yes'});
    expect((origin.upcoming, origin.tasks), (false, false));
  });

  for (final (size, key) in [(phone, 'link.add-task'), (computer, 'link.add-task')]) {
    screenTest('"Add task" tells it, also when pressed twice: ${size.width.toInt()}px', size: size, (core) async {
      final browser = FakeBrowser(core);
      final router = await openApp(core, '/upcoming?who=me', me: member());
      final at = core.tester.getCenter(byId(key));
      await core.tester.tapAt(at);
      await core.tester.tapAt(at);
      await core.wait();
      expect(addressOf(router), '/tasks/new');
      expect(told(router), ('/upcoming?who=me', true, false));
      expect(browser.addresses, ['/upcoming?who=me', '/tasks/new']);
    });
  }

  screenTest('an editor opened by hand returns to Now', (core) async {
    final router = await openApp(core, '/tasks/t1', me: member());
    expect(told(router), ('/now', false, false));
  });

  for (final (address, expected) in [
    ('/upcoming?who=me', ('/upcoming?who=me', true, false)),
    ('/tasks?q=a%26b&sort=az', ('/tasks?q=a%26b&sort=az', false, true)),
    ('/things/p1', ('/things/p1', false, false)),
    ('/now', ('/now', false, false)),
  ]) {
    screenTest('it holds through a sign-in, from $address', (core) async {
      final router = await openApp(core, address, me: member());
      openEditor(screen(core), '/tasks/t1');
      await core.wait();
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
      core.socket.say('session.ended');
      await core.wait();
      expect(router.state.uri.path, '/signin');
      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      expect(router.state.uri.path, '/tasks/t1');
      expect(told(router), expected);
      returnFromEditor(screen(core), origin(router));
      await core.wait();
      expect(addressOf(router), expected.$1);
    });
  }

  for (final back in ['//elsewhere.example', 'https://elsewhere.example', '/%5Celsewhere.example', '/tasks/new', 'x']) {
    screenTest('a made-up way back in the address is Now: $back', (core) async {
      final address = Uri(path: '/tasks/t1', queryParameters: {'back': back});
      expect(told(await openApp(core, '$address', me: member())), ('/now', false, false));
    });
  }

  screenTest('it holds with the browser\'s Back', (core) async {
    final browser = FakeBrowser(core);
    final router = await openApp(core, '/tasks?q=mow', me: member());
    openEditor(screen(core), '/tasks/t1');
    await core.wait();
    router.go('/house');
    await core.wait();
    await browser.back();
    expect(addressOf(router), '/tasks/t1');
    expect(told(router), ('/tasks?q=mow', false, true));
  });

  coreTest(
    'it holds after a reload',
    (core) async {
      core.tester.platformDispatcher.defaultRouteNameTestValue = '/tasks/t1';
      addTearDown(core.tester.platformDispatcher.clearDefaultRouteNameTestValue);
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      await core.tester.pumpWidget(UncontrolledProviderScope(container: core.container, child: const HomeganizrApp()));
      await core.wait();
      final router = core.container.read(routerProvider);
      expect(addressOf(router), '/tasks/t1');
      expect(told(router), ('/tasks?q=mow', false, true));
      await core.tester.pumpWidget(const SizedBox());
      await core.wait();
    },
    overrides: [
      openedWithProvider.overrideWithValue({'from': '/tasks?q=mow', 'tasks': true}),
    ],
  );

  group('a task saved for a later day', () {
    Future<(GoRouter, String?)> save(Core core, String from) async {
      final router = await openApp(core, from, me: member());
      openEditor(screen(core), '/tasks/new');
      await core.wait();
      returnFromEditor(screen(core), origin(router), savedFor: '2026-12-09');
      await core.wait();
      return (router, takeSavedFor(screen(core)));
    }

    const line = 'Saved. It will show on Now on Wednesday 9 December 2026.';

    // Now takes the word as it opens, so nothing is left for a second call.
    screenTest('goes to Now with the filter, which says so and has taken the word', (core) async {
      final (router, day) = await save(core, '/now?who=me');
      expect((addressOf(router), day), ('/now?who=me', null));
      expect(find.text(line), findsOneWidget);
    });

    screenTest('from another screen goes to Now too', (core) async {
      final (router, day) = await save(core, '/things');
      expect((addressOf(router), day), ('/now', null));
      expect(find.text(line), findsOneWidget);
    });

    for (final from in ['/upcoming?who=me', '/tasks?q=mow&sort=az', '/things/p1']) {
      screenTest('returns to $from, and says nothing', (core) async {
        final (router, day) = await save(core, from);
        expect((addressOf(router), day), (from, null));
      });
    }

    screenTest('is not told to the next member', (core) async {
      core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
      await openApp(core, '/tasks/new', me: member());
      final context = screen(core);
      returnFromEditor(context, const EditorOrigin('/things'), savedFor: '2026-12-09');
      core.session.signOut().ignore();
      await core.wait();
      expect(takeSavedFor(core.tester.element(find.byType(Navigator).first)), isNull);
    });
  });
}
