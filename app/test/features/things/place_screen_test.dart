import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'places/house.dart';

void main() {
  setUpAll(loadFonts);

  final gone = find.text("This place isn't here any more.");

  for (final (name, size) in [('phone', const Size(375, 1400)), ('computer', computer)]) {
    screenTest('it shows the path, the kind, the places inside and its keys, on the $name', size: size, (core) async {
      core.server.handlers[listPlaces] = (_) => json(200, house);
      final router = await openApp(core, '/things/cupboard', me: member());
      expect(linksIn(core.tester, byId('section.path')), ['Things', 'Home', 'Garage']);
      expect(find.text('PLACE'), findsOneWidget);
      expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Cupboard');
      expect(linksIn(core.tester, byId('section.inside')), ['Shelf']);
      for (final key in ['button.rename', 'button.move', 'link.label', 'button.delete']) {
        expect(byId(key), findsOneWidget, reason: key);
      }
      expectWordsApart(core.tester);
      await core.tester.tap(byId('link.path.garage'));
      await core.wait();
      expect(addressOf(router), '/things/garage');
      expect(find.text('ROOM'), findsOneWidget);
      expect(linksIn(core.tester, byId('section.inside')), ['Cupboard']);
    });
  }

  screenTest('Home has no Move and no Delete', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await openApp(core, '/things/home', me: member());
    expect(find.text('THE TOP OF THE HOUSE'), findsOneWidget);
    expect(linksIn(core.tester, byId('section.path')), ['Things']);
    expect(byId('button.rename'), findsOneWidget);
    expect(byId('button.move'), findsNothing);
    expect(byId('button.delete'), findsNothing);
  });

  screenTest('a place without others inside says so; at the tenth level a line says why nothing can be added', (
    core,
  ) async {
    core.server.handlers[listPlaces] = (_) => json(200, [
      home,
      for (var level = 2; level <= 10; level++) place('L$level', level == 2 ? 'home' : 'l${level - 1}'),
    ]);
    final router = await openApp(core, '/things/l10', me: member());
    expect(find.text('No places inside this one.'), findsOneWidget);
    expect(find.textContaining('A path holds 10 places'), findsOneWidget);
    router.go('/things/l9');
    await core.wait();
    expect(find.textContaining('A path holds 10 places'), findsNothing);
  });

  screenTest('an unknown place is not here any more, and the way back has the focus', (core) async {
    core.server.handlers[listPlaces] = (_) => json(200, house);
    final router = await openApp(core, '/things/nowhere', me: member());
    expect(gone, findsOneWidget);
    expect(core.tester.getSemantics(byId('link.things')), isSemantics(isFocused: true));
    await core.tester.tap(byId('link.things'));
    await core.wait();
    expect(addressOf(router), '/things');
  });

  screenTest('it follows places.changed: a new name shows; deleted elsewhere, it says so and gives a way back', (
    core,
  ) async {
    final held = Held();
    core.server.handlers[listPlaces] = held.call;
    await openApp(core, '/things/cupboard', me: member());
    expect(byId('loading.places'), findsOneWidget);
    held.answer(json(200, house));
    await core.wait();
    await tab(core.tester);
    core.socket.say('places.changed');
    await core.wait();
    held.answer(
      json(200, [
        for (final place in house) place['id'] == 'cupboard' ? {...place, 'name': 'Locker'} : place,
      ]),
    );
    await core.wait();
    expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Locker');

    core.server.handlers[listPlaces] = (_) => json(200, house.take(3).toList());
    core.socket.say('places.changed');
    await core.wait();
    expect(gone, findsOneWidget);
    expect(byId('link.things'), findsOneWidget);
  });

  screenTest('a first read that failed offers to try again', (core) async {
    core.server.handlers[listPlaces] = (_) => refusal(403, 'no');
    await openApp(core, '/things/cupboard', me: member());
    expect(find.text('The places could not be loaded.'), findsOneWidget);
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await core.tester.tap(byId('button.places.retry'));
    await core.wait();
    expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Cupboard');
  });
}
