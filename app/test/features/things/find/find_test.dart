import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support.dart';
import 'support.dart';

const _search = 'GET /api/v1/search';
const _path = [
  {'id': 'home', 'name': 'Home'},
  {'id': 'garage', 'name': 'Garage'},
];

Map<String, Object?> _found({bool more = false, List<String> items = const ['Drill']}) => {
  'more': more,
  'results': [
    for (final name in items) {'kind': 'item', 'id': name.toLowerCase(), 'name': name, 'path': _path},
    {'kind': 'place', 'id': 'garage', 'name': 'Garage', 'path': _path},
  ],
};
const _nothing = {'results': <Object?>[], 'more': false};

void main() {
  setUpAll(loadFonts);

  Finder input() => find.byType(EditableText);
  EditableText editable(Core core) => core.tester.widget<EditableText>(input());

  Future<void> type(Core core, String text) async {
    await core.tester.enterText(input(), text);
    await core.wait();
  }

  /// Moves the time, then lets the request that started at its end go.
  Future<void> pass(Core core, int milliseconds) async {
    await core.wait(Duration(milliseconds: milliseconds));
    await core.wait();
  }

  List<Object?> terms(Core core) => [
    for (final request in core.server.sent)
      if (request.path == '/api/v1/search') request.queryParameters['q'],
  ];

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    thingsTest('it waits for typing to stop, and a result shows its path and opens, on the $name', size: size, (
      core,
    ) async {
      core.server.handlers[_search] = (_) => json(200, _found(more: true));
      final router = await openApp(core, '/things', me: member());
      expect(find.text('The house'), findsOneWidget);
      await type(core, 'dr');
      await pass(core, 200);
      await type(core, ' drill ');
      expect(addressOf(router), '/things?q=+drill+');
      expect(find.text('The house'), findsNothing);
      expect(byId('loading.find'), findsOneWidget);
      await pass(core, 299);
      expect(terms(core), isEmpty);
      await pass(core, 1);
      expect(terms(core), ['drill']);
      expect(byId('loading.find'), findsNothing);
      expect(find.text('Home › Garage'), findsNWidgets(2));
      expect(find.textContaining('More than 50 match'), findsOneWidget);
      expect(find.descendant(of: byId('row.found.garage'), matching: find.text('PLACE')), findsOneWidget);
      expect(find.descendant(of: byId('row.found.drill'), matching: find.text('PLACE')), findsNothing);
      expectWordsApart(core.tester, within: byId('section.found'));
      expect(linksIn(core.tester, byId('section.found')), ['Drill', 'Garage']);

      await core.tester.tap(byId('link.found.drill'));
      await core.wait();
      expect(addressOf(router), '/things/garage?mark=drill');
    });
  }

  thingsTest('a place opens its page', (core) async {
    core.server.handlers[_search] = (_) => json(200, _found());
    final router = await openApp(core, '/things?q=gar', me: member());
    await core.tester.tap(byId('link.found.garage'));
    await core.wait();
    expect(addressOf(router), '/things/garage');
  });

  thingsTest('the address holds the search, and the number found is said once', (core) async {
    final said = <Object?>[];
    core.tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(SystemChannels.accessibility, (
      message,
    ) async {
      final map = message! as Map<Object?, Object?>;
      if (map['type'] == 'announce') said.add((map['data']! as Map<Object?, Object?>)['message']);
      return null;
    });
    addTearDown(
      () => core.tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        SystemChannels.accessibility,
        null,
      ),
    );
    core.server.handlers[_search] = (_) => json(200, _found());
    await openApp(core, '/things?q=drill', me: member());
    expect(editable(core).controller.text, 'drill');
    expect(terms(core).toSet(), {'drill'});
    expect(said, ['2 found']);
    core.socket.say('items.changed');
    await core.wait();
    expect(said, ['2 found']);
  });

  thingsTest('nothing found is said, and "Clear the search" brings the screen back', (core) async {
    core.server.handlers[_search] = (_) => json(200, _nothing);
    final router = await openApp(core, '/things?q=piano', me: member());
    expect(find.text('Nothing by that name'), findsOneWidget);
    await core.tester.tap(byId('button.found.clear'));
    await core.wait();
    expect(editable(core).controller.text, '');
    expect(editable(core).focusNode.hasPrimaryFocus, isTrue);
    expect(find.text('The house'), findsOneWidget);
    expect(addressOf(router), '/things');
  });

  thingsTest('the key that clears gives the field the focus only when it has gone itself', (core) async {
    core.server.handlers[_search] = (_) => json(200, _nothing);
    await openApp(core, '/things?q=piano', me: member());
    // Within one frame, the web engine would take the focus away again.
    await core.tester.tap(byId('button.found.clear'));
    expect(editable(core).focusNode.hasPrimaryFocus, isFalse);
    await core.wait();
    expect(byId('button.found.clear'), findsNothing);
    expect(editable(core).focusNode.hasPrimaryFocus, isTrue);
  });

  thingsTest('Escape empties the field and keeps the focus there', (core) async {
    core.server.handlers[_search] = (_) => json(200, _nothing);
    final router = await openApp(core, '/things', me: member());
    await type(core, 'piano');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await core.wait(const Duration(seconds: 1));
    expect(addressOf(router), '/things');
    expect(find.text('The house'), findsOneWidget);
    expect(editable(core).focusNode.hasPrimaryFocus, isTrue);
    expect(terms(core), isEmpty);
  });

  thingsTest('a refused search is said, is not asked again by itself, and "Try again" sends one request', (core) async {
    core.server.handlers[_search] = (_) => refusal(429, 'too_many_requests');
    await openApp(core, '/things', me: member());
    await type(core, 'drill');
    await pass(core, 300);
    expect(find.textContaining('Too many searches'), findsOneWidget);
    await core.wait(const Duration(seconds: 20));
    expect(core.server.count(_search), 1);

    final held = Held();
    core.server.handlers[_search] = held.call;
    await core.tester.tap(byId('button.find.retry'));
    await core.tester.tap(byId('button.find.retry'));
    await core.wait();
    expect(core.server.count(_search), 2);
    held.answer(json(200, _found()));
    await core.wait();
    expect(byId('link.found.drill'), findsOneWidget);
  });

  thingsTest('earlier results stay while the next ones load, and open results follow a live change', (core) async {
    final held = Held();
    core.server.handlers[_search] = held.call;
    await openApp(core, '/things', me: member());
    await type(core, 'dr');
    await pass(core, 300);
    held.answer(json(200, _found()));
    await core.wait();
    await type(core, 'dri');
    await pass(core, 300);
    expect(byId('link.found.drill'), findsOneWidget);
    expect(byId('loading.find'), findsOneWidget);
    held.answer(json(200, _found(items: ['Drip tray'])));
    await core.wait();
    expect(find.text('Drill'), findsNothing);
    expect(byId('link.found.drip tray'), findsOneWidget);

    core.socket.say('items.changed');
    await core.wait();
    expect(byId('loading.find'), findsNothing);
    held.answer(json(200, _found(items: ['Drill bits'])));
    await core.wait();
    expect(byId('link.found.drill bits'), findsOneWidget);
  });

  thingsTest('typing in the middle keeps the caret where it is', (core) async {
    core.server.handlers[_search] = (_) => json(200, _nothing);
    await openApp(core, '/things', me: member());
    await type(core, 'dill');
    core.tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: 'drill', selection: TextSelection.collapsed(offset: 2)),
    );
    await pass(core, 400);
    expect(editable(core).controller.text, 'drill');
    expect(editable(core).controller.selection.baseOffset, 2);
  });
}
