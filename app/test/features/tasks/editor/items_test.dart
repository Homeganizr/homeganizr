import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support.dart';
import '../../things/items/entries.dart' as things;
import '../entries.dart' as sent;
import 'editor.dart';

const _search = 'GET /api/v1/search';
const _full = 'A task holds 20 items at most. Remove one to choose another.';

/// An item on a task, in the garage.
Map<String, Object?> _on(String name, {int? quantity, int? minimum, String? expires}) =>
    things.located(name, quantity: quantity, minimum: minimum, expires: expires);

Map<String, Object?> _task(List<Map<String, Object?>> items, {String title = 'Mow'}) =>
    sent.task(title, id: taskId, items: items);

String _itemsOf(String place) => 'GET /api/v1/places/$place/items';

extension on Core {
  /// The household has these [items]: the lists of the places and the reads of one item answer them.
  void have(List<Map<String, Object?>> items) {
    for (final place in ['home', 'kitchen', 'sink', 'garage']) {
      server.handlers[_itemsOf(place)] = (_) => json(
        200,
        things.page([
          for (final item in items)
            if (item['place_id'] == place) item,
        ]),
      );
    }
    for (final item in items) {
      server.handlers['GET /api/v1/items/${item['id']}'] = (_) => json(200, things.detail(item));
    }
  }

  void gone(String id) => server.handlers['GET /api/v1/items/$id'] = (_) => refusal(404, 'item_not_found');

  /// Somebody else did something: the task is now [task].
  Future<void> hear(String event, Map<String, Object?> task) async {
    server.handlers[readTask] = (_) => json(200, task);
    socket.say(event);
    await settle();
  }

  Future<void> openChoice() async {
    await press('button.items.choose');
    await wait(const Duration(seconds: 1));
  }

  /// Chooses an item in the garage.
  Future<void> choose(String id) async {
    await openChoice();
    await press('button.picker.place.garage');
    await press('button.picker.item.$id');
    await wait(const Duration(seconds: 1));
  }

  /// The items on the field, from top to bottom.
  List<String> get shown => linksIn(tester, byId('section.task-items'));

  Future<Map<String, Object?>> save() async {
    server.handlers[putTask] = (_) => json(200, saved());
    await press('button.save');
    return body(putTask);
  }
}

void main() {
  setUpAll(loadFonts);

  screenTest('each item says where it is, how many are left, and what Things says of it', size: tall, (core) async {
    await core.openEditor(
      task: _task([
        _on('Filter', quantity: 1, minimum: 2, expires: '2030-01-01'),
        _on('Glue', quantity: 4, minimum: 2, expires: today),
        _on('Ladder'),
      ]),
    );
    expect(core.shown, ['Filter', 'Glue', 'Ladder']);
    for (final words in ['Home › Garage', 'RUNNING LOW', '1 left, keep at least 2']) {
      expect(core.words('row.item.filter', words), findsOneWidget, reason: words);
    }
    expect(core.words('row.item.filter', 'EXPIRING SOON'), findsNothing);
    expect(core.words('row.item.glue', 'Quantity: 4'), findsOneWidget);
    expect(core.words('row.item.glue', 'RUNNING LOW'), findsNothing);
    expect(core.words('row.item.ladder', 'Home › Garage'), findsOneWidget);
    expect(find.textContaining('Quantity'), findsOneWidget);
  });

  group('what the save says of the items', () {
    screenTest('nothing, when they were not changed', size: tall, (core) async {
      await core.openEditor(task: _task([_on('Filter')]));
      await core.type('title', 'Mow the lawn');
      expect(await core.save(), isNot(contains('item_ids')));
    });

    screenTest('nothing, when what was changed was put back', size: tall, (core) async {
      core.have([_on('Filter')]);
      await core.openEditor(task: _task([_on('Filter')]));
      await core.press('button.item.remove.filter');
      await core.choose('filter');
      expect(core.shown, ['Filter']);
      expect(await core.save(), isNot(contains('item_ids')));
    });

    screenTest('all of them, when one was added', size: tall, (core) async {
      core.have([_on('Filter'), _on('Ladder')]);
      await core.openEditor(task: _task([_on('Filter')]));
      await core.choose('ladder');
      expect(core.shown, ['Filter', 'Ladder']);
      expect(saidIn(core.tester), contains('Ladder is on the task.'));
      expect(isFocused(core.tester, 'button.items.choose'), isTrue);
      expect((await core.save())['item_ids'], ['filter', 'ladder']);
    });

    screenTest('an empty list, when the last one was taken off', size: tall, (core) async {
      await core.openEditor(task: _task([_on('Filter')]));
      await core.pressTwice('button.item.remove.filter');
      expect(core.shown, isEmpty);
      expect((await core.save())['item_ids'], isEmpty);
    });

    screenTest('for a new task: what was chosen, or nothing', size: tall, (core) async {
      core.have([_on('Filter')]);
      core.server.handlers[postTask] = (_) => json(201, saved());
      final router = await core.openEditor();
      await core.type('title', 'Mow');
      await core.press('button.save');
      expect(core.body(postTask), isNot(contains('item_ids')));
      core.openAt(router, 'new', from: '/house');
      await core.settle();
      await core.type('title', 'Mow');
      await core.choose('filter');
      await core.pressTwice('button.save');
      expect(core.server.count(postTask), 2);
      expect(core.body(postTask)['item_ids'], ['filter']);
    });
  });

  screenTest('the focus goes to the next Remove key, and from the last one to the key that chooses', size: tall, (
    core,
  ) async {
    await core.openEditor(task: _task([_on('Filter'), _on('Glue')]));
    await tabTo(core.tester, 'button.item.remove.filter');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.settle();
    expect(core.shown, ['Glue']);
    expect(isFocused(core.tester, 'button.item.remove.glue'), isTrue);
    expect(core.tester.getSemantics(byId('button.item.remove.glue')).label, 'Take Glue off the task');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.settle();
    expect(isFocused(core.tester, 'button.items.choose'), isTrue);
    expect(core.server.count(putTask), 0);
  });

  screenTest('with 20 items none can be added, and a line says why', size: const Size(1280, 5000), (core) async {
    await core.openEditor(task: _task([for (var i = 0; i < 20; i++) _on('Item$i')]));
    expect(find.text(_full), findsOneWidget);
    await core.press('button.items.choose');
    expect(byId('dialog.picker'), findsNothing);
    await core.press('button.item.remove.item3');
    expect(find.text(_full), findsNothing);
    core.have([_on('Glue')]);
    await core.choose('glue');
    expect(core.shown, hasLength(20));
    expect(find.text(_full), findsOneWidget);
  });

  for (final code in ['item_not_found', 'too_many_task_items']) {
    screenTest('a refusal ($code) stands at the items', size: tall, (core) async {
      core.have([_on('Filter')]);
      core.server.handlers[putTask] = (_) => refusal(422, code);
      await core.openEditor(task: _task([]));
      await core.choose('filter');
      await core.press('button.save');
      expect(core.words('note.field.items', 'Server words.'), findsOneWidget);
      expect(isFocused(core.tester, 'button.items.choose'), isTrue);
      await core.press('button.item.remove.filter');
      expect(core.words('note.field.items', 'Server words.'), findsNothing);
    });
  }

  group('a change from elsewhere', () {
    screenTest('of the set shows when the member did not change it', size: tall, (core) async {
      await core.openEditor(task: _task([_on('Filter')]));
      await core.hear('tasks.changed', _task([_on('Glue')]));
      expect(core.shown, ['Glue']);
      expect(await core.save(), isNot(contains('item_ids')));
    });

    screenTest('of the set leaves what the member chose', size: tall, (core) async {
      core.have([_on('Filter'), _on('Ladder'), _on('Glue')]);
      await core.openEditor(task: _task([_on('Filter')]));
      await core.choose('ladder');
      await core.hear('tasks.changed', _task([_on('Glue')]));
      expect(core.shown, ['Filter', 'Ladder']);
      expect((await core.save())['item_ids'], ['filter', 'ladder']);
    });

    screenTest('of the item itself shows, saved or only chosen', size: tall, (core) async {
      core.have([_on('Filter', quantity: 5), _on('Ladder', quantity: 2)]);
      await core.openEditor(task: _task([_on('Filter', quantity: 5)]));
      await core.choose('ladder');
      expect(core.words('row.item.ladder', 'Quantity: 2'), findsOneWidget);
      core.have([
        {..._on('Ladder', quantity: 1, minimum: 2, expires: '2026-12-04'), 'name': 'Steps', 'place_id': 'kitchen'},
      ]);
      await core.hear(
        'items.changed',
        _task([
          {..._on('Filter', quantity: 4), 'name': 'AC filter'},
        ]),
      );
      expect(core.shown, ['AC filter', 'Steps']);
      expect(core.words('row.item.filter', 'Quantity: 4'), findsOneWidget);
      for (final words in ['Home › Kitchen', 'RUNNING LOW', 'EXPIRING SOON', '1 left, keep at least 2']) {
        expect(core.words('row.item.ladder', words), findsOneWidget, reason: words);
      }
      expect((await core.save())['item_ids'], ['filter', 'ladder']);
    });

    screenTest('that deletes a saved item takes it off, and the save goes on', size: tall, (core) async {
      await core.openEditor(task: _task([_on('Filter'), _on('Glue')]));
      core.gone('filter');
      await core.hear('items.changed', _task([_on('Glue')]));
      expect(core.shown, ['Glue']);
      expect(await core.save(), isNot(contains('item_ids')));
    });

    screenTest('that deletes a saved item takes it off a set that the member changed', size: tall, (core) async {
      core.have([_on('Filter'), _on('Ladder')]);
      await core.openEditor(task: _task([_on('Filter')]));
      await core.choose('ladder');
      core.gone('filter');
      await core.hear('items.changed', _task([]));
      expect(core.shown, ['Ladder']);
      expect((await core.save())['item_ids'], ['ladder']);
    });

    screenTest('that deletes a chosen item takes it off, and the set follows the task again', size: tall, (core) async {
      core.have([_on('Filter'), _on('Ladder')]);
      await core.openEditor(task: _task([_on('Filter')]));
      await core.choose('ladder');
      core.gone('ladder');
      await core.hear('items.changed', _task([_on('Filter')]));
      expect(core.shown, ['Filter']);
      await core.hear('tasks.changed', _task([_on('Filter'), _on('Glue')]));
      expect(core.shown, ['Filter', 'Glue']);
      expect(await core.save(), isNot(contains('item_ids')));
    });

    screenTest('that no message told: the refused save finds it out, and the next one goes', size: tall, (core) async {
      core.have([_on('Filter'), _on('Ladder')]);
      await core.openEditor(task: _task([_on('Filter')]));
      await core.choose('ladder');
      core.gone('ladder');
      core.server.handlers[putTask] = (_) => refusal(422, 'item_not_found');
      await core.press('button.save');
      expect(core.shown, ['Filter']);
      expect(core.words('note.field.items', 'Server words.'), findsOneWidget);
      expect(await core.save(), isNot(contains('item_ids')));
    });
  });

  group('the choice', () {
    screenTest('opens at the first place of the task, shows the path, and what is chosen already', size: tall, (
      core,
    ) async {
      core.have([_on('Filter'), _on('Ladder')]);
      await core.openEditor(
        task: {
          ..._task([_on('Filter')]),
          'steps': const <Object?>[],
          'places': [sent.place('Garage', id: 'garage'), sent.place('Kitchen', id: 'kitchen')],
        },
      );
      await core.openChoice();
      expect(isFocused(core.tester, 'button.picker.path.garage'), isTrue);
      expect(core.words('button.picker.item.ladder', 'Home › Garage'), findsOneWidget);
      expect(core.words('button.picker.item.filter', 'CHOSEN'), findsOneWidget);
      expect(core.tester.getSemantics(byId('button.picker.item.filter')).label, 'Filter, Home › Garage, Chosen');
      await core.press('button.picker.item.filter');
      expect(byId('dialog.picker'), findsOneWidget);
      await core.pressTwice('button.picker.item.ladder');
      expect(byId('dialog.picker'), findsNothing);
      expect(core.shown, ['Filter', 'Ladder']);
    });

    screenTest('a place with no items says so', size: tall, (core) async {
      core.have([]);
      await core.openEditor();
      await core.openChoice();
      expect(byId('button.picker.place.garage'), findsOneWidget);
      expect(find.text('No items in Home.'), findsOneWidget);
      await core.press('button.picker.place.garage');
      expect(find.text('No items in Garage.'), findsOneWidget);
    });

    screenTest('the search is that of Things: items are chosen, places open', size: tall, (core) async {
      core.have([_on('Filter')]);
      final asked = <String?>[];
      core.server.handlers[_search] = (request) {
        asked.add(request.queryParameters['q'] as String?);
        return json(200, {
          'results': [
            {
              'kind': 'item',
              'id': 'filter',
              'name': 'Filter',
              'path': [things.home, things.garage],
            },
            {
              'kind': 'place',
              'id': 'garage',
              'name': 'Garage',
              'path': [things.home, things.garage],
            },
          ],
          'more': true,
        });
      };
      await core.openEditor();
      await core.openChoice();
      await core.type('picker.find', 'f');
      await core.type('picker.find', 'fil');
      expect(find.text('Searching…'), findsOneWidget);
      await core.wait(const Duration(milliseconds: 400));
      await core.settle();
      expect(asked, ['fil']);
      expect(core.words('button.picker.item.filter', 'Home › Garage'), findsOneWidget);
      expect(find.textContaining('More than 50 match'), findsOneWidget);
      await core.press('button.picker.place.garage');
      expect(isFocused(core.tester, 'button.picker.path.garage'), isTrue);
      expect(core.typed('picker.find'), '');
      await core.press('button.picker.item.filter');
      await core.wait(const Duration(seconds: 1));
      expect(core.shown, ['Filter']);
    });

    screenTest('nothing found is said, and Escape empties the search first, then closes', size: tall, (core) async {
      core.have([]);
      core.server.handlers[_search] = (_) => json(200, {'results': <Object?>[], 'more': false});
      await core.openEditor();
      await core.openChoice();
      await core.type('picker.find', 'piano');
      await core.wait(const Duration(milliseconds: 400));
      await core.settle();
      expect(find.text('Nothing by that name'), findsOneWidget);
      await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await core.settle();
      expect(core.typed('picker.find'), '');
      expect(byId('dialog.picker'), findsOneWidget);
      await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await core.wait(const Duration(seconds: 1));
      expect(byId('dialog.picker'), findsNothing);
      expect(isFocused(core.tester, 'button.items.choose'), isTrue);
    });

    screenTest('a long place shows more, and a failed read can be tried again', size: tall, (core) async {
      core.have([]);
      core.server.handlers[_itemsOf('home')] = (_) => refusal(403, 'no');
      await core.openEditor();
      await core.openChoice();
      expect(find.text('Server words.'), findsOneWidget);
      core.server.handlers[_itemsOf('home')] = (request) => json(
        200,
        request.queryParameters['cursor'] == null
            ? things.page([things.item('Glue', place: 'home')], next: 'c')
            : things.page([things.item('Tape', place: 'home')]),
      );
      await core.press('button.picker.items.retry');
      expect(byId('button.picker.item.tape'), findsNothing);
      await core.press('button.picker.more');
      expect(byId('button.picker.item.tape'), findsOneWidget);
      expect(byId('button.picker.more'), findsNothing);
    });
  });

  group('from the task to the item', () {
    Future<GoRouter> open(Core core) async {
      core.have([_on('Filter')]);
      final router = await core.openEditor(task: _task([_on('Filter')]), from: '/house');
      await core.type('title', 'Typed');
      await core.pressTwice('link.item.filter');
      expect(addressOf(router), '/things/items/filter');
      expect(core.typed('item.name'), 'Filter');
      return router;
    }

    for (final key in ['link.item.back', 'link.item.cancel', 'button.item.save']) {
      screenTest('$key leads back to the task, which leads where it came from', size: tall, (core) async {
        final router = await open(core);
        await core.press(key);
        expect(addressOf(router), '/tasks/$taskId');
        expect(core.typed('title'), 'Mow', reason: 'leaving the editor keeps nothing that was typed');
        await core.press('link.cancel');
        expect(addressOf(router), '/house');
      });
    }

    for (final (state, shows, answer) in <(String, String, Handler)>[
      ('that is still loading', 'loading.item', Held().call),
      ('that is not there any more', 'link.item.gone', (_) => refusal(404, 'item_not_found')),
    ]) {
      screenTest('the system back on an item $state leads to the task, which leads where it came from', size: tall, (
        core,
      ) async {
        final router = await core.openEditor(task: _task([_on('Filter')]), from: '/house');
        core.server.handlers['GET /api/v1/items/filter'] = answer;
        await core.press('link.item.filter');
        expect(addressOf(router), '/things/items/filter');
        expect(byId(shows), findsOneWidget);
        await core.tester.binding.handlePopRoute();
        await core.settle();
        expect(addressOf(router), '/tasks/$taskId');
        expect(core.typed('title'), 'Mow');
        await core.press('link.cancel');
        expect(addressOf(router), '/house');
      });
    }

    screenTest('a deleted item leads back to the task without it', size: tall, (core) async {
      final router = await open(core);
      core.server.handlers['DELETE /api/v1/items/filter'] = (_) => noContent();
      await core.press('button.item.delete');
      core.server.handlers[readTask] = (_) => json(200, _task([]));
      await core.press('button.item.delete.confirm');
      await core.wait(const Duration(seconds: 1));
      await core.settle();
      expect(addressOf(router), '/tasks/$taskId');
      expect(core.shown, isEmpty);
    });
  });

  for (final (size, name) in [(const Size(375, 9000), 'phone'), (const Size(1280, 12000), 'computer')]) {
    for (final scale in [1.0, 3.12]) {
      screenTest('a long name and a long path fit the $name with text $scale times as large', size: size, (core) async {
        core.tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
        final long = {
          ..._on('Filter', quantity: 1, minimum: 9999, expires: today),
          'name': 'Filtres de rechange pour la climatisation du salon, modèle anticonstitutionnellement long',
          'path': [
            things.home,
            for (var i = 0; i < 8; i++) {'id': 'p$i', 'name': 'Étagère du fond à gauche numéro $i'},
          ],
        };
        core.have([long]);
        await core.openEditor(task: _task([long]), language: 'fr');
        expectWordsApart(core.tester, within: byId('section.task-items'));
        await core.openChoice();
        await core.press('button.picker.place.garage');
        expectWordsApart(core.tester, within: byId('dialog.picker'));
      });
    }
  }
}
