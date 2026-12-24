import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/app.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/features/components_sheet/components_screen.dart';
import 'package:homeganizr/features/components_sheet/routes.dart';

import '../support.dart';

const _member = [
  '/now',
  '/upcoming',
  '/tasks',
  '/tasks/new',
  '/tasks/t1',
  '/things',
  '/things/items/i1',
  '/things/lists',
  '/things/p1',
  '/things/p1/label',
  '/house',
];
const _signedOut = ['/signin', '/create'];
const _links = ['/confirm', '/join', '/forgot-password', '/reset-password'];

void main() {
  /// The app at [path], with [me] signed in or with nobody.
  Future<GoRouter> openApp(Core core, String path, {Map<String, Object?>? me, Handler? answer}) async {
    core.server.handlers['GET /api/v1/me'] = answer ?? (_) => me == null ? notSignedIn() : json(200, me);
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    final router = core.container.read(routerProvider)..go(path);
    await core.tester.pumpWidget(UncontrolledProviderScope(container: core.container, child: const HomeganizrApp()));
    await core.wait();
    await core.wait(const Duration(seconds: 1));
    return router;
  }

  void screenTest(String name, Future<void> Function(Core core) body) => coreTest(name, (core) async {
    await body(core);
    await core.tester.pumpWidget(const SizedBox());
  });

  String at(GoRouter router) => router.routerDelegate.currentConfiguration.uri.toString();

  for (final path in [..._member, ..._links]) {
    screenTest('a member can open $path', (core) async {
      final router = await openApp(core, path, me: member());
      expect(at(router), path);
      expect(find.text(path), findsOneWidget);
    });
  }

  screenTest('/ leads to Now', (core) async {
    expect(at(await openApp(core, '/', me: member())), '/now');
  });

  for (final path in _signedOut) {
    screenTest('a member who opens $path goes to Now', (core) async {
      expect(at(await openApp(core, path, me: member())), '/now');
    });
  }

  for (final path in [..._signedOut, ..._links]) {
    screenTest('$path needs no session', (core) async {
      expect(at(await openApp(core, path)), path);
      expect(find.text(path), findsOneWidget);
    });
  }

  for (final path in _member.skip(1)) {
    screenTest('nobody signed in: $path leads to sign-in, and a sign-in comes back to it', (core) async {
      final router = await openApp(core, '$path?who=me');
      expect(router.state.uri.path, '/signin');
      expect(core.server.requests, isNot(contains('GET /api/v1/places')));
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      expect(at(router), '$path?who=me');
    });
  }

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

  screenTest('after "Sign out" the next sign-in opens Now', (core) async {
    final router = await openApp(core, '/house', me: member());
    await core.done(core.session.signOut());
    await core.wait();
    expect(at(router), '/signin');
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait();
    expect(at(router), '/now');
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
    expect(find.text('/house'), findsNothing);
    expect(find.text('Checking who is signed in…'), findsOneWidget);
    held.answer(json(200, member()));
    await core.wait();
    await core.tester.pump();
    expect(find.text('/house'), findsOneWidget);
  });

  screenTest('when the server cannot say who is signed in, "Try again" asks again', (core) async {
    await openApp(core, '/house', answer: (_) => refusal(503, 'unavailable'));
    expect(find.text('Could not reach the server to check who is signed in.'), findsOneWidget);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
    await core.tester.tap(find.text('Try again'));
    await core.wait();
    expect(find.text('/house'), findsOneWidget);
  });

  for (final me in [null, member()]) {
    screenTest('an unknown address shows that there is no page, ${me == null ? 'signed out' : 'signed in'}', (
      core,
    ) async {
      final router = await openApp(core, '/no/such/page', me: me);
      expect(at(router), '/no/such/page');
      expect(find.text('There is no page at this address.'), findsOneWidget);
    });
  }

  for (final path in ['/confirm', '/join', '/reset-password']) {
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
