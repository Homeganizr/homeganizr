import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/app.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/components_sheet/components_screen.dart';
import 'package:homeganizr/features/components_sheet/routes.dart';
import 'package:homeganizr/shell/shell.dart';

import '../../design/support.dart' show byId;
import '../support.dart';

/// The addresses of a member, each with the heading of its screen.
const _member = {
  '/now': 'Now',
  '/upcoming': 'Upcoming',
  '/tasks': 'All tasks',
  '/tasks/new': 'New task',
  '/tasks/t1': 'Edit task',
  '/things': 'Things',
  '/things/items/i1': 'Edit item',
  '/things/lists': 'Expiring soon',
  '/things/p1': 'Garage',
  '/things/p1/label': 'Print label',
  '/house': 'House',
};
const _signedOut = ['/signin', '/join', '/forgot-password', '/reset-password'];

void main() {
  /// The app at [path], with [me] signed in or with nobody.
  Future<GoRouter> openApp(Core core, String path, {Map<String, Object?>? me, Handler? answer}) async {
    core.server.handlers['GET /api/v1/me'] = answer ?? (_) => me == null ? notSignedIn() : json(200, me);
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    core.server.handlers['GET /api/v1/places'] = (_) => json(200, [
      {'id': 'home', 'name': 'Home'},
      {'id': 'p1', 'name': 'Garage', 'parent_id': 'home'},
    ]);
    core.server.handlers['GET /api/v1/items/i1'] = (_) =>
        json(200, {'id': 'i1', 'place_id': 'p1', 'name': 'Drill', 'tasks': <Object?>[], 'more_tasks': false});
    for (final place in ['home', 'p1']) {
      core.server.handlers['GET /api/v1/places/$place/items'] = (_) => json(200, {'items': <Object>[]});
    }
    final router = core.container.read(routerProvider)..go(path);
    await core.tester.pumpWidget(UncontrolledProviderScope(container: core.container, child: const HomeganizrApp()));
    await core.wait();
    await core.wait(const Duration(seconds: 1));
    return router;
  }

  void screenTest(String name, Future<void> Function(Core core) body) => coreTest(name, (core) async {
    await body(core);
    // The screen lets go of its queries and timers before the test counts what is left.
    await core.tester.pumpWidget(const SizedBox());
    await core.wait();
  });

  String at(GoRouter router) => router.routerDelegate.currentConfiguration.uri.toString();

  Finder heading(String text) => find.widgetWithText(Heading, text);

  for (final MapEntry(key: path, value: title) in _member.entries) {
    screenTest('a member can open $path', (core) async {
      final router = await openApp(core, path, me: member());
      expect(at(router), path);
      expect(heading(title), findsOneWidget);
      expect(find.byType(ShellPage), findsOneWidget);
    });
  }

  screenTest('a member can open /reset-password', (core) async {
    expect(at(await openApp(core, '/reset-password', me: member())), '/reset-password');
    expect(find.byType(ShellPage), findsNothing);
  });

  screenTest('/ leads to Now', (core) async {
    expect(at(await openApp(core, '/', me: member())), '/now');
  });

  for (final path in ['/signin', '/setup', '/join', '/forgot-password']) {
    screenTest('a member who opens $path without a link goes to Now', (core) async {
      expect(at(await openApp(core, path, me: member())), '/now');
    });
  }

  for (final path in _signedOut) {
    screenTest('$path needs no session', (core) async {
      expect(at(await openApp(core, path)), path);
      expect(find.byType(ShellPage), findsNothing);
    });
  }

  for (final path in _member.keys.skip(1)) {
    screenTest('nobody signed in: $path leads to sign-in, and a sign-in comes back to it', (core) async {
      final router = await openApp(core, '$path?who=me');
      expect(router.state.uri.path, '/signin');
      expect(core.server.requests, isNot(contains('GET /api/v1/places')));
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      expect(at(router), '$path?who=me');
    });
  }

  group('a server without a household', () {
    const ask = 'GET /api/v1/setup';
    ResponseBody waits(Object _) => noContent();

    for (final path in ['/', '/now', '/tasks', '/setup', ..._signedOut, '/no/such/page']) {
      screenTest('$path leads to its first run', (core) async {
        core.server.handlers[ask] = waits;
        final router = await openApp(core, path);
        expect(at(router), '/setup');
        expect(heading('Set up your household'), findsOneWidget);
        expect(find.byType(ShellPage), findsNothing);
      });
    }

    screenTest('an address opened later leads there too, but not the one of the server', (core) async {
      core.server.handlers[ask] = waits;
      final router = await openApp(core, '/setup');
      for (final (path, leadsTo) in [('/signin', '/setup'), ('/house?x=1', '/setup'), ('/server', '/server')]) {
        router.go(path);
        await core.wait();
        expect(at(router), leadsTo);
      }
    });

    screenTest('a member is not made to wait for the question', (core) async {
      await openApp(core, '/now', me: member());
      expect(core.server.count(ask), 0);
    });

    screenTest('once there is a household, /setup leads to sign-in', (core) async {
      expect(at(await openApp(core, '/setup')), '/signin');
      expect(core.server.count(ask), 1);
    });

    screenTest('without an answer to the question nobody knows, and "Try again" asks again', (core) async {
      core.server.handlers[ask] = (_) => refusal(503, 'unavailable');
      final router = await openApp(core, '/house');
      expect(at(router), '/house');
      core.server.handlers[ask] = waits;
      await core.tester.tap(byId('button.session.retry'));
      await core.wait();
      expect(at(router), '/setup');
    });

    screenTest('somebody sets it up elsewhere: the window finds out when it comes back to the front', (core) async {
      core.server.handlers[ask] = waits;
      final router = await openApp(core, '/setup');
      core.session.windowShown();
      await core.wait();
      expect(at(router), '/setup');
      core.server.handlers[ask] = (_) => json(500, null);
      core.session.windowShown();
      await core.wait();
      expect(at(router), '/setup');
      core.server.handlers[ask] = (_) => refusal(404, 'not_found');
      core.session.windowShown();
      await core.wait();
      expect(at(router), '/signin');
    });
  });

  screenTest('nobody signed in: Now leads to sign-in alone, because a sign-in opens Now anyway', (core) async {
    expect(at(await openApp(core, '/now')), '/signin');
  });

  screenTest('a sign-in from /signin itself opens Now', (core) async {
    final router = await openApp(core, '/signin');
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(at(router), '/now');
  });

  screenTest('a made-up return address leads to Now', (core) async {
    final router = await openApp(core, '/signin?from=%2F%2Fevil.example');
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(at(router), '/now');
  });

  screenTest('a sign-in comes back to the search and the hash of the address', (core) async {
    final router = await openApp(core, '/house?x=1#frag');
    expect(at(router), '/signin?from=%2Fhouse%3Fx%3D1%23frag');
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(at(router), '/house?x=1#frag');
  });

  screenTest('a hash that holds a token does not get into the return address', (core) async {
    expect(at(await openApp(core, '/house?x=1#token=secret')), '/signin?from=%2Fhouse%3Fx%3D1');
  });

  screenTest('a member at a return address that cannot be decoded goes to Now', (core) async {
    final router = await openApp(core, '/signin?from=/%25FF', me: member());
    expect(at(router), '/now');
    expect(find.byType(ShellPage), findsOneWidget);
  });

  screenTest('after "Sign out" the next sign-in opens Now', (core) async {
    final router = await openApp(core, '/house', me: member());
    await core.done(core.session.signOut());
    await core.wait();
    expect(at(router), '/signin');
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(at(router), '/now');
  });

  screenTest('after "Sign out", an address of the app, as from the Back key, shows sign-in and nothing of the app', (
    core,
  ) async {
    final router = await openApp(core, '/house', me: member());
    await core.done(core.session.signOut());
    await core.wait();
    router.go('/tasks');
    await core.wait();
    expect(at(router), '/signin');
    expect(find.byType(ShellPage), findsNothing);
  });

  screenTest('another tab signed out: sign-in, and the next one comes back to the address of this tab', (core) async {
    final router = await openApp(core, '/house?x=1', me: member());
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.wait();
    await core.wait();
    expect(router.state.uri.path, '/signin');
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(at(router), '/house?x=1');
  });

  screenTest('a session that ends by itself comes back to the same place', (core) async {
    final router = await openApp(core, '/house', me: member());
    core.server.handlers['GET /api/v1/places'] = (_) => notSignedIn();
    await core.failureOf(core.container.read(apiProvider).places.listPlaces());
    await core.wait();
    expect(router.state.uri.path, '/signin');
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(at(router), '/house');
  });

  screenTest('the way to sign-in and back takes the place of the address, so Back never leads into the gate', (
    core,
  ) async {
    final told = <(String, bool)>[];
    core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method == 'routeInformationUpdated') {
        final info = call.arguments as Map<Object?, Object?>;
        told.add((info['uri']! as String, info['replace']! as bool));
      }
      return null;
    });
    addTearDown(
      () => core.tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, null),
    );
    final held = Held();
    await openApp(core, '/house', answer: held.call);
    told.clear();
    held.answer(notSignedIn());
    await core.wait();
    await core.wait();
    expect(told, [('/signin?from=%2Fhouse', true)]);
    told.clear();
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(told, [('/house', true)]);
    told.clear();
    await core.done(core.session.signOut());
    await core.wait();
    expect(told, [('/signin', true)]);
  });

  screenTest('while the app does not know who is signed in, it stays and shows no screen', (core) async {
    final held = Held();
    final router = await openApp(core, '/house', answer: held.call);
    expect(at(router), '/house');
    expect(heading('House'), findsNothing);
    expect(find.text('Checking who is signed in…'), findsOneWidget);
    expect(byId('loading.session'), findsOneWidget);
    held.answer(json(200, member()));
    await core.wait();
    await core.tester.pump();
    expect(heading('House'), findsOneWidget);
  });

  screenTest('when the server cannot say who is signed in, "Try again" asks again', (core) async {
    await openApp(core, '/house', answer: (_) => refusal(503, 'unavailable'));
    expect(find.text('Could not reach the server to check who is signed in.'), findsOneWidget);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
    expect(byId('button.session.server'), findsOneWidget);
    await core.tester.tap(byId('button.session.retry'));
    await core.wait();
    expect(heading('House'), findsOneWidget);
  });

  for (final me in [null, member()]) {
    screenTest('an unknown address shows that there is no page, ${me == null ? 'signed out' : 'signed in'}', (
      core,
    ) async {
      final router = await openApp(core, '/no/such/page', me: me);
      expect(at(router), '/no/such/page');
      expect(heading('There is no page here'), findsOneWidget);
      // The menu of a member is not there for somebody else.
      expect(find.byType(ShellPage), me == null ? findsNothing : findsOneWidget);
    });
  }

  for (final path in ['/join', '/reset-password']) {
    screenTest('the secret of $path leaves the address', (core) async {
      final router = await openApp(core, '$path#token=secret');
      expect(at(router), path);
      expect(core.server.requests.join(), isNot(contains('secret')));
      expect(core.storage.values.toString(), isNot(contains('secret')));
    });
  }

  screenTest('a debug build opens the component sheet at its address without a session', (core) async {
    await openApp(core, componentsPath);
    expect(find.byType(ComponentsScreen), findsOneWidget);
  });
}
