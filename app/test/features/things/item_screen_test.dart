import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'find/support.dart';

const _drill = 'GET /api/v1/items/drill';

Map<String, Object?> _item({String name = 'Drill', String place = 'garage'}) => {
  'id': 'drill',
  'place_id': place,
  'name': name,
  'notes': 'Charger too.',
  'quantity': 2,
  'minimum': 1,
  'expires_on': '2999-03-02',
};

void main() {
  setUpAll(loadFonts);

  String typedIn(Core core, String field) => core.tester
      .widget<EditableText>(find.descendant(of: byId('field.$field'), matching: find.byType(EditableText)))
      .controller
      .text;

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    thingsTest('an item shows what is stored and where it is, on the $name', size: size, (core) async {
      final held = Held();
      core.server.handlers[_drill] = held.call;
      final router = await openApp(core, '/things/items/drill', me: member());
      expect(byId('loading.item'), findsOneWidget);
      // The live connection asked once more.
      while (held.waiting > 0) {
        held.answer(json(200, _item()));
      }
      await core.wait();
      expect(byId('loading.item'), findsNothing);
      expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Edit item');
      expect(typedIn(core, 'item.name'), 'Drill');
      expect(typedIn(core, 'item.notes'), 'Charger too.');
      expect((typedIn(core, 'item.quantity'), typedIn(core, 'item.minimum')), ('2', '1'));
      expect(typedIn(core, 'item.expiry'), '2999-03-02');
      expect(find.text('Home › Garage'), findsOneWidget);
      expect(byId('heading.item.delete'), findsOneWidget);
      expectWordsApart(core.tester);
      await core.tester.tap(byId('link.item.back'));
      await core.wait();
      expect(addressOf(router), '/things/garage');
    });
  }

  thingsTest('a new item starts in the place of the address, else in Home, and reads no item', (core) async {
    final router = await openApp(core, '/things/items/new?place=kitchen', me: member());
    expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'New item');
    expect(find.text('Home › Kitchen'), findsOneWidget);
    expect(byId('heading.item.delete'), findsNothing);
    expect(core.server.requests.where((request) => request.contains('/items')), isEmpty);
    router.go('/things/items/new');
    await core.wait();
    expect(find.text('Home'), findsOneWidget);
  });

  thingsTest('a first read that failed: "Try again" sends one request for two presses', (core) async {
    core.server.handlers[_drill] = (_) => refusal(403, 'no');
    await openApp(core, '/things/items/drill', me: member());
    expect(find.text('Server words.'), findsOneWidget);
    final before = core.server.count(_drill);
    final held = Held();
    core.server.handlers[_drill] = held.call;
    await core.tester.tap(byId('button.item.retry'));
    await core.tester.tap(byId('button.item.retry'));
    await core.wait();
    expect(core.server.count(_drill), before + 1);
    held.answer(json(200, _item()));
    await core.wait();
    expect(typedIn(core, 'item.name'), 'Drill');
  });

  thingsTest('one that is gone says so, and its key to Things has the focus', (core) async {
    core.server.handlers[_drill] = (_) => refusal(404, 'item_not_found');
    final router = await openApp(core, '/things/items/drill', me: member());
    expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, "This item isn't here any more.");
    expect(core.server.count(_drill), 1);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'back to Things');
    await core.tester.tap(byId('link.item.gone'));
    await core.wait();
    expect(addressOf(router), '/things');
  });

  thingsTest('one deleted elsewhere while it is open says so', (core) async {
    core.server.handlers[_drill] = (_) => json(200, _item());
    await openApp(core, '/things/items/drill', me: member());
    await core.tester.tap(byId('field.item.name'));
    await core.wait();
    core.server.handlers[_drill] = (_) => refusal(404, 'item_not_found');
    core.socket.say('items.changed');
    await core.wait();
    expect(byId('field.item.name'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'back to Things');
  });

  thingsTest('a later read that failed keeps the form, with the reason above it', (core) async {
    core.server.handlers[_drill] = (_) => json(200, _item());
    await openApp(core, '/things/items/drill', me: member());
    core.server.handlers[_drill] = (_) => refusal(403, 'no');
    core.socket.say('items.changed');
    await core.wait();
    expect(typedIn(core, 'item.name'), 'Drill');
    expect(find.text('Server words.'), findsOneWidget);
  });
}
