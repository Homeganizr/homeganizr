import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'places/entries.dart';

void main() {
  setUpAll(loadFonts);

  late final retry = byId('button.places.retry');
  List<String> names(Core core) => linksIn(core.tester, byId('section.tree'));
  const all = ['Home', 'Kitchen', 'Garage', 'Cupboard', 'Shelf', 'Attic', 'Garden'];
  const rooms = ['Home', 'Kitchen', 'Garage', 'Attic', 'Garden'];
  Future<void> press(Core core, String id) async {
    await core.tester.tap(byId(id));
    await core.wait();
  }

  for (final (name, size) in [('phone', const Size(375, 1800)), ('computer', computer)]) {
    screenTest('it shows Home, the rooms and what is inside them, on the $name', size: size, (core) async {
      core.server.handlers[listPlaces] = (_) => json(200, house);
      await openApp(core, '/things', me: member());
      expect(names(core), rooms);
      expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Things');
      expect(byId('link.add-item'), size == computer ? findsOneWidget : findsNothing);
      expect(byId('link.add-task'), findsNothing);
      expect(byId('handle.home'), findsNothing);
      await press(core, 'button.fold.garage');
      await press(core, 'button.fold.cupboard');
      expect(names(core), all);
      double left(String place) => core.tester.getTopLeft(byId('row.place.$place')).dx;
      expect(left('kitchen') - left('home'), 14);
      expect(left('shelf') - left('cupboard'), 14);
      expectWordsApart(core.tester, within: byId('section.tree'));
    });
  }

  screenTest(
    'on a phone the keys to the lists come first, then the tree, Home\'s items and its picture; a search '
    'takes their place',
    size: const Size(375, 2400),
    (core) async {
      core.server.handlers[listPlaces] = (_) => json(200, house);
      core.server.handlers['GET /api/v1/places/home/items'] = (_) => json(200, {'items': <Object>[]});
      final router = await openApp(core, '/things', me: member());
      await core.wait();
      final tops = [
        for (final part in ['section.lists', 'section.tree', 'heading.picture']) core.tester.getTopLeft(byId(part)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(find.text('In Home'), findsOneWidget);
      expect(find.text('No things yet'), findsOneWidget);
      router.go('/things?q=drill');
      await core.wait();
      expect(byId('section.tree'), findsNothing);
      router.go('/things');
      await core.wait();
      expect(byId('section.tree'), findsOneWidget);
    },
  );

  for (final language in ['fr', 'es']) {
    for (final path in ['/things', '/things/cupboard']) {
      screenTest('the words of $path stay apart in $language on a phone', size: const Size(320, 2600), (core) async {
        core.server.handlers[listPlaces] = (_) => json(200, house);
        await openApp(core, path, me: member(language: language));
        expect(core.tester.takeException(), isNull);
        expectWordsApart(core.tester);
      });
    }
  }

  screenTest('past the fifth level the tree stops indenting', size: const Size(375, 1800), (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, [
      home,
      for (var level = 1; level < 10; level++) place('L$level', level == 1 ? 'home' : 'l${level - 1}'),
    ]);
    await openApp(core, '/things', me: member());
    for (var level = 1; level < 9; level++) {
      await press(core, 'button.fold.l$level');
    }
    double left(int level) => core.tester.getTopLeft(byId('row.place.l$level')).dx;
    expect(left(5) - left(1), 4 * 14);
    expect(left(9), left(5));
    expectWordsApart(core.tester, within: byId('section.tree'));
  });

  screenTest('the tree starts folded; what is opened stays open until the session ends', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
    final router = await openApp(core, '/things', me: member());
    final fold = byId('button.fold.garage');
    expect(names(core), rooms);
    expect(core.tester.getSemantics(fold), isSemantics(label: 'Places inside Garage', isExpanded: false));
    await press(core, 'button.fold.garage');
    // The branch inside stays folded until it is opened too.
    const opened = ['Home', 'Kitchen', 'Garage', 'Cupboard', 'Attic', 'Garden'];
    expect(names(core), opened);
    expect(core.tester.getSemantics(fold), isSemantics(isExpanded: true));
    router.go('/upcoming');
    await core.wait();
    router.go('/things');
    await core.wait();
    expect(names(core), opened);
    await press(core, 'button.fold.garage');
    expect(names(core), rooms);
    await press(core, 'button.fold.garage');

    await core.done(core.session.signOut());
    await core.wait();
    await core.done(core.session.signIn(email: 'sam@example.test', password: 'x'));
    router.go('/things');
    await core.wait();
    await core.wait();
    expect(names(core), rooms);
  });

  screenTest('a place added inside a folded branch opens the way to it, for who added it', (core) async {
    final server = PlacesOnServer(core);
    core.server.handlers['POST /api/v1/places'] = (_) {
      server.all = [...server.all, place('Box', 'cupboard')];
      return json(201, place('Box', 'cupboard'));
    };
    final router = await openApp(core, '/things/cupboard', me: member());
    await typeIn(core.tester, 'place.new', 'Box');
    await press(core, 'button.place.add');
    router.go('/things');
    await core.wait();
    expect(names(core), ['Home', 'Kitchen', 'Garage', 'Cupboard', 'Shelf', 'Box', 'Attic', 'Garden']);
  });

  screenTest('the way to a new place opens also when the member has left its page before the answer', (core) async {
    final server = PlacesOnServer(core);
    final held = Held();
    core.server.handlers['POST /api/v1/places'] = held.call;
    final router = await openApp(core, '/things/cupboard', me: member());
    await typeIn(core.tester, 'place.new', 'Box');
    await press(core, 'button.place.add');
    router.go('/things');
    await core.wait();
    expect(names(core), rooms);
    server.all = [...server.all, place('Box', 'cupboard')];
    held.answer(json(201, place('Box', 'cupboard')));
    await core.wait();
    await core.wait();
    expect(names(core), ['Home', 'Kitchen', 'Garage', 'Cupboard', 'Shelf', 'Box', 'Attic', 'Garden']);
  });

  screenTest('a place that somebody else adds inside a folded branch leaves it folded', (core) async {
    final server = PlacesOnServer(core);
    await openApp(core, '/things', me: member());
    server.all = [...server.all, place('Box', 'garage'), place('Jar', 'kitchen')];
    await server.signal();
    expect(names(core), rooms);
    expect(core.tester.getSemantics(byId('button.fold.kitchen')), isSemantics(isExpanded: false));
  });

  screenTest('a name takes the room up to the keys, the same with a fold key and without', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await openApp(core, '/things', me: member());
    Rect at(String id) => core.tester.getRect(byId(id));
    final row = at('row.place.garage');
    // A key of 36px that ends 12px before the edge of the row, and 8px between it and the name.
    expect(row.right - at('button.fold.garage').right, closeTo(12, 1));
    for (final id in ['garage', 'attic']) {
      expect(row.right - at('link.place.$id').right, closeTo(56, 1), reason: id);
    }
  });

  screenTest('a name opens its place', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    final router = await openApp(core, '/things', me: member());
    await core.tester.tap(byId('link.place.garage'));
    await core.wait();
    expect(addressOf(router), '/things/garage');
  });

  screenTest('without rooms it says so', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, [home]);
    await openApp(core, '/things', me: member());
    expect(find.text('No rooms yet'), findsOneWidget);
    expect(names(core), ['Home']);
  });

  screenTest('a read that failed: "Try again" pressed twice reads once', (core) async {
    core.server.handlers[listPlaces] = (_) => refusal(403, 'no');
    await openApp(core, '/things', me: member());
    expect(find.text('Server words.'), findsOneWidget);
    final held = Held();
    core.server.handlers[listPlaces] = held.call;
    final before = core.server.count(listPlaces);
    await core.tester.tap(retry);
    await core.tester.tap(retry);
    await core.wait();
    expect(core.server.count(listPlaces), before + 1);
    expect(core.tester.getSemantics(retry), isSemantics(isEnabled: false, isFocused: true));
    held.answer(json(200, house));
    await core.wait();
    expect(retry, findsNothing);
    expect(names(core), rooms);
  });

  screenTest('a later read that failed: the tree stays, and a note says so', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await openApp(core, '/things', me: member());
    core.server.handlers[listPlaces] = (_) => refusal(409, 'no');
    core.socket.say('places.changed');
    await core.wait();
    expect(names(core), rooms);
    expect(find.descendant(of: byId('note.places'), matching: retry), findsOneWidget);
  });

  screenTest('it follows places.changed; when the focused row goes, the same control of the next one has the focus', (
    core,
  ) async {
    final held = Held();
    core.server.handlers[listPlaces] = held.call;
    await openApp(core, '/things', me: member());
    expect(byId('loading.places'), findsOneWidget);
    held.answer(json(200, house));
    await core.wait();
    Future<void> focusHandle(String place) async {
      for (var i = 0; i < 60; i++) {
        if (core.tester.getSemantics(byId('handle.$place')).flagsCollection.isFocused == Tristate.isTrue) return;
        await tab(core.tester);
      }
      fail('the handle of $place never took the focus');
    }

    await focusHandle('attic');
    core.socket.say('places.changed');
    await core.wait();
    held.answer(json(200, [...house.where((place) => place['id'] != 'attic'), place('Pool', 'home')]));
    await core.wait();
    expect(names(core), ['Home', 'Kitchen', 'Garage', 'Garden', 'Pool']);
    expect(core.tester.getSemantics(byId('handle.garden')), isSemantics(isFocused: true));

    // Its name has the focus now, and the place is the last one: the one above it follows.
    await focusHandle('pool');
    await tab(core.tester);
    core.socket.say('places.changed');
    await core.wait();
    held.answer(json(200, house.where((place) => place['id'] != 'attic').toList()));
    await core.wait();
    expect(core.tester.getSemantics(byId('link.place.garden')), isSemantics(isFocused: true));
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    expect(byId('section.inside'), findsOneWidget);
  });
}
