import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:homeganizr/design/design.dart';

import '../features/demo.dart';
import '../features/frame_entries.dart';
import '../features/support.dart';
import '../features/tasks/entries.dart' as sent;
import '../features/things/places/entries.dart' show house, listPlaces;

final _banner = byId('note.demo');

void _answer(Core core) {
  core.server.handlers[listPlaces] = (_) => json(200, house);
  core.server.handlers['GET /api/v1/now'] = (_) => json(200, sent.now());
}

void main() {
  setUpAll(loadFonts);

  const screens = {
    '/now': true,
    '/house': true,
    '/me': true,
    '/things/garage': true,
    '/things/items/new': true,
    '/tasks/new': true,
    '/nowhere': true,
    '/signin': false,
    '/forgot-password': false,
    '/join': false,
    '/server': false,
    '/no/where': false,
  };

  for (final size in [phone, computer]) {
    screenTest('it is on every screen at ${size.width}, once, and not on a normal server', size: size, (core) async {
      _answer(core);
      onDemo(core, 'store');
      final router = await openApp(core, '/now', me: me());
      for (final path in screens.keys.where((path) => screens[path]!)) {
        router.go(path);
        await core.wait();
        expect(_banner, findsOneWidget, reason: path);
      }
    });

    screenTest('it is on every signed-out screen at ${size.width}', size: size, (core) async {
      onDemo(core, 'store');
      final router = await openApp(core, '/signin');
      for (final path in screens.keys.where((path) => !screens[path]!)) {
        router.go(path);
        await core.wait();
        expect(_banner, findsOneWidget, reason: path);
      }
    });

    screenTest('a normal server has none at ${size.width}', size: size, (core) async {
      _answer(core);
      onDemo(core, null);
      final router = await openApp(core, '/now', me: me());
      expect(core.server.count(health), 1);
      for (final path in ['/now', '/house', '/me']) {
        router.go(path);
        await core.wait();
        expect(_banner, findsNothing);
        expect(find.textContaining('demo'), findsNothing);
      }
    });
  }

  for (final (language, timeFormat, words) in [
    (
      'en',
      'h12',
      'This is a demo. On Thursday 31 December 2099 at 3:00\u00a0AM, everything goes back to how it began.',
    ),
    ('fr', 'h24', 'C\'est une démo. Le jeudi 31 décembre 2099 à 03:00, '),
    ('es', 'h24', 'Esto es una demo. Todo vuelve a estar como al principio: jueves 31 de diciembre de 2099, 03:00.'),
  ]) {
    screenTest('it says the day and the time in $language, for a screen reader too', (core) async {
      _answer(core);
      onDemo(core, 'public');
      await openApp(
        core,
        '/now',
        me: me(language: language, timeFormat: timeFormat),
      );
      final node = core.tester.getSemantics(_banner).getSemanticsData();
      expect(node.label, startsWith(words));
      expect(node.flagsCollection.isLiveRegion, isFalse);
    });
  }

  screenTest('after a reset it names the next one', (core) async {
    final first = core.time.now().add(const Duration(minutes: 20));
    onDemo(core, 'public', resets: first);
    await openApp(core, '/signin');
    final before = core.tester.getSemantics(_banner).label;
    onDemo(core, 'public');
    await core.wait(const Duration(minutes: 21));
    expect(core.tester.getSemantics(_banner).label, isNot(before));
    expect(core.tester.getSemantics(_banner).label, contains('31 December 2099'));
  });

  for (final width in [320.0, 375.0, 1280.0]) {
    for (final scale in [1.0, 3.12]) {
      for (final language in ['en', 'fr', 'es']) {
        screenTest('its words stand apart at $width in $language, $scale times as large', size: Size(width, 12000), (
          core,
        ) async {
          core.tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
          _answer(core);
          onDemo(core, 'public');
          await openApp(core, '/now', me: me(language: language));
          expect(_banner, findsOneWidget);
          expectWordsApart(core.tester, within: find.byType(PageScroll));
        });
      }
    }
  }
}
