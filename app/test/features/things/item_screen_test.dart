import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/things/items/counting.dart';
import 'package:homeganizr/features/things/pictures/unsent.dart';
import 'package:homeganizr/features/things/pictures/uploads.dart';

import '../support.dart';
import 'find/support.dart';
import 'pictures/support.dart' show FakePictureDevice, offered;

const _drill = 'GET /api/v1/items/drill';

Map<String, Object?> _item({String name = 'Drill', String place = 'garage'}) => {
  'id': 'drill',
  'place_id': place,
  'name': name,
  'notes': 'Charger too.',
  'quantity': 2,
  'minimum': 1,
  'expires_on': '2999-03-02',
  // Only a read of the item says these.
  'tasks': <Object?>[],
  'more_tasks': false,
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
      expect(typedIn(core, 'item.expiry'), '03/02/2999');
      expect(find.text('Home › Garage'), findsOneWidget);
      expect(byId('heading.item.delete'), findsOneWidget);
      expectWordsApart(core.tester);
      await core.tester.tap(byId('link.item.back'));
      await core.wait();
      expect(addressOf(router), '/things/garage');
    });
  }

  thingsTest('a new item starts in the place of the address, else in Home, and reads no item', (core) async {
    await openApp(core, '/things/items/new?place=kitchen', me: member());
    expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'New item');
    expect(find.text('Home › Kitchen'), findsOneWidget);
    expect(byId('heading.item.delete'), findsNothing);
    expect(core.server.requests.where((request) => request.contains('/items')), isEmpty);
  });

  thingsTest('without a place in the address, a new item goes to Home', size: phone, (core) async {
    await openApp(core, '/things/items/new', me: member());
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

  const post = 'POST /api/v1/items';
  const patch = 'PATCH /api/v1/items/drill';
  const saw = {'id': 'saw', 'place_id': 'garage', 'name': 'Saw'};

  List<Object?> bodies(Core core, String request) => [
    for (final sent in core.server.sent)
      if ('${sent.method} ${sent.path}' == request) jsonDecode(sent.data as String),
  ];
  Future<void> type(Core core, String field, String text) async {
    await core.tester.enterText(find.descendant(of: byId('field.$field'), matching: find.byType(EditableText)), text);
    await core.wait();
  }

  Future<void> press(Core core, String id, {int times = 1}) async {
    // A field that has just taken the focus still scrolls into view.
    await core.wait(const Duration(milliseconds: 300));
    await core.tester.ensureVisible(byId(id));
    await core.wait();
    for (var i = 0; i < times; i++) {
      await core.tester.tap(byId(id), warnIfMissed: i == 0);
    }
    await core.wait();
    await core.wait();
  }

  bool hasFocus(Core core, String field) => core.tester
      .widget<EditableText>(find.descendant(of: byId('field.$field'), matching: find.byType(EditableText)))
      .focusNode
      .hasFocus;

  /// Opens the drill, whose reads answer what [now] holds.
  Future<GoRouter> openDrill(Core core, Map<String, Object?> Function() now) {
    core.server.handlers[_drill] = (_) => json(200, now());
    return openApp(core, '/things/items/drill', me: member());
  }

  for (final (name, size) in [('phone', phone), ('computer', computer)]) {
    thingsTest('a new item is added with what was typed, once, on the $name', size: size, (core) async {
      final held = Held();
      core.server.handlers[post] = held.call;
      final router = await openApp(core, '/things/items/new?place=garage', me: member());
      await type(core, 'item.name', ' Saw ');
      await type(core, 'item.quantity', '1');
      await press(core, 'button.item.save', times: 2);
      held.answer(json(201, saw));
      await core.wait();
      expect(bodies(core, post), [
        {'place_id': 'garage', 'name': 'Saw', 'quantity': 1},
      ]);
      expect(addressOf(router), '/things/garage?mark=saw');
    });
  }

  thingsTest('a missing name or a wrong number is said at its field, and nothing is sent', (core) async {
    await openApp(core, '/things/items/new?place=garage', me: member());
    await press(core, 'button.item.save');
    expect(find.textContaining('An item needs a name'), findsOneWidget);
    expect(hasFocus(core, 'item.name'), isTrue);
    await type(core, 'item.name', 'Saw');
    expect(find.textContaining('An item needs a name'), findsNothing);
    for (final (field, typed) in [('item.quantity', '1.5'), ('item.minimum', '12345')]) {
      await type(core, field, typed);
      await press(core, 'button.item.save');
      expect(find.textContaining('Enter a whole number'), findsOneWidget);
      expect(typedIn(core, field), typed);
      expect(hasFocus(core, field), isTrue);
      await type(core, field, '');
    }
    await type(core, 'item.expiry', '31/31/2027');
    await press(core, 'button.item.save');
    expect(find.textContaining('Enter a whole date'), findsOneWidget);
    expect(core.server.count(post), 0);
  });

  thingsTest('a refusal shows the server\'s words, in view, and keeps what was typed', size: phone, (core) async {
    core.server.handlers[post] = (_) => refusal(409, 'too_many_items');
    await openApp(core, '/things/items/new?place=garage', me: member());
    await type(core, 'item.name', 'Saw');
    await core.tester.testTextInput.receiveAction(TextInputAction.done);
    await core.wait();
    await core.wait();
    final note = find.text('Server words.');
    expect(note, findsOneWidget);
    expect(core.tester.getRect(note).bottom, lessThan(core.tester.getRect(byId('button.item.save')).top));
    expect(core.tester.getRect(note).top, greaterThan(0));
    expect(typedIn(core, 'item.name'), 'Saw');
    core.server.handlers[post] = (_) => refusal(422, 'invalid_name');
    await press(core, 'button.item.save');
    expect(find.descendant(of: byId('note.field.item.name'), matching: find.text('Server words.')), findsOneWidget);
    expect(hasFocus(core, 'item.name'), isTrue);
  });

  thingsTest('an edit sends only what changed, and clears with the contract\'s flags', (core) async {
    core.server.handlers[patch] = (_) => json(200, _item());
    await openDrill(core, _item);
    await type(core, 'item.notes', '');
    await type(core, 'item.minimum', '');
    await type(core, 'item.expiry', '');
    await press(core, 'button.item.save', times: 2);
    expect(bodies(core, patch), [
      {'notes': '', 'no_minimum': true, 'no_expiry': true},
    ]);
  });

  thingsTest('Save without a change sends nothing and opens the place', (core) async {
    final router = await openDrill(core, _item);
    await type(core, 'item.name', 'Drill 2');
    await type(core, 'item.name', 'Drill');
    await press(core, 'button.item.save');
    expect(core.server.count(patch), 0);
    expect(addressOf(router), '/things/garage?mark=drill');
  });

  thingsTest('a change made elsewhere shows in the fields not typed in, and is not sent back', (core) async {
    core.server.handlers[patch] = (_) => json(200, _item());
    var now = _item();
    await openDrill(core, () => now);
    await type(core, 'item.name', 'Drill 2');
    now = {..._item(name: 'Borer'), 'notes': 'Changed.', 'quantity': 5, 'expires_on': '2999-04-05'};
    core.socket.say('items.changed');
    await core.wait();
    expect(typedIn(core, 'item.name'), 'Drill 2');
    expect(typedIn(core, 'item.notes'), 'Changed.');
    expect((typedIn(core, 'item.quantity'), typedIn(core, 'item.expiry')), ('5', '04/05/2999'));
    await press(core, 'button.item.save');
    expect(bodies(core, patch), [
      {'name': 'Drill 2'},
    ]);
  });

  thingsTest('a count that waits is sent before the save', (core) async {
    const count = 'POST /api/v1/items/drill/quantity-changes';
    final held = Held();
    core.server.handlers[count] = held.call;
    core.server.handlers[patch] = (_) => json(200, _item());
    await openDrill(core, _item);
    core.container.read(countingProvider.notifier).press('drill', name: 'Drill', quantity: 2, by: 1);
    await core.wait();
    expect(typedIn(core, 'item.quantity'), '3');
    await type(core, 'item.quantity', '8');
    await press(core, 'button.item.save');
    expect((core.server.count(count), core.server.count(patch)), (1, 0));
    held.answer(json(200, {..._item(), 'quantity': 3}));
    await core.wait();
    await core.wait();
    expect(bodies(core, patch), [
      {'quantity': 8},
    ]);
  });

  thingsTest('another member takes over while Save waits for a count: the edit is not sent in their session', (
    core,
  ) async {
    const count = 'POST /api/v1/items/drill/quantity-changes';
    final held = Held();
    core.server.handlers[count] = held.call;
    core.server.handlers[patch] = (_) => json(200, _item());
    await openDrill(core, _item);
    core.container.read(countingProvider.notifier).press('drill', name: 'Drill', quantity: 2, by: 1);
    await core.wait();
    await type(core, 'item.name', 'Drill 2');
    await press(core, 'button.item.save');
    expect((core.server.count(count), core.server.count(patch)), (1, 0));
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    await core.done(core.session.refresh());
    expect(core.state.me?.member.id, 'alex');
    held.answer(json(200, {..._item(), 'quantity': 3}));
    await core.wait();
    await core.wait();
    expect(core.server.count(patch), 0);
  });

  thingsTest('Save on an item deleted meanwhile says it is gone, though no read has said so', (core) async {
    core.server.handlers[patch] = (_) => refusal(404, 'item_not_found');
    await openDrill(core, _item);
    await type(core, 'item.name', 'Drill 2');
    await press(core, 'button.item.save');
    expect(find.text("This item isn't here any more."), findsOneWidget);
  });

  thingsTest('"Change place" chooses where a new item goes, and sends nothing by itself', (core) async {
    core.server.handlers[post] = (_) => json(201, {...saw, 'place_id': 'kitchen'});
    await openApp(core, '/things/items/new', me: member());
    await type(core, 'item.name', 'Saw');
    await press(core, 'button.item.place');
    await core.tester.tap(find.descendant(of: byId('dialog.picker'), matching: find.text('Kitchen')).first);
    await core.wait();
    await core.tester.tap(_pickerKey('Choose'));
    await core.wait();
    expect(byId('dialog.picker'), findsNothing);
    expect(find.text('Home › Kitchen'), findsOneWidget);
    expect(core.server.count(post), 0);
    await press(core, 'button.item.save');
    expect(bodies(core, post), [
      {'place_id': 'kitchen', 'name': 'Saw'},
    ]);
  });

  thingsTest('"Move" moves the item at once, with one request, and keeps what was typed', (core) async {
    const put = 'PUT /api/v1/items/drill/place';
    var now = _item();
    final held = Held();
    core.server.handlers[put] = held.call;
    await openDrill(core, () => now);
    await type(core, 'item.name', 'Drill 2');
    await press(core, 'button.item.place');
    await core.tester.tap(find.descendant(of: byId('dialog.picker'), matching: find.text('Home')).first);
    await core.wait();
    await core.tester.tap(find.descendant(of: byId('dialog.picker'), matching: find.text('Kitchen')).first);
    await core.wait();
    await core.tester.tap(_pickerKey('Move here'));
    await core.tester.tap(_pickerKey('Move here'), warnIfMissed: false);
    await core.wait();
    now = _item(place: 'kitchen');
    held.answer(json(200, now));
    await core.wait();
    await core.wait();
    expect(bodies(core, put), [
      {'place_id': 'kitchen'},
    ]);
    expect(byId('dialog.picker'), findsNothing);
    expect(find.text('Home › Kitchen'), findsOneWidget);
    expect(typedIn(core, 'item.name'), 'Drill 2');
    expect([for (final said in core.tester.takeAnnouncements()) said.message], contains('Drill moved to Kitchen.'));
  });

  thingsTest('Delete asks, sends once, and leads to the place; a live event meanwhile takes nothing away', (
    core,
  ) async {
    const delete = 'DELETE /api/v1/items/drill';
    final held = Held();
    core.server.handlers[delete] = held.call;
    final router = await openDrill(core, _item);
    await press(core, 'button.item.delete');
    expect(find.text('Delete Drill?'), findsOneWidget);
    expect(find.textContaining('It is taken out of Garage'), findsOneWidget);
    await core.tester.tap(byId('button.item.delete.confirm'));
    await core.tester.tap(byId('button.item.delete.confirm'), warnIfMissed: false);
    await core.wait();
    core.server.handlers[_drill] = (_) => refusal(404, 'item_not_found');
    core.socket.say('items.changed');
    await core.wait();
    expect(byId('dialog.item.delete'), findsOneWidget);
    held.answer(noContent());
    await core.wait();
    await core.wait();
    expect(addressOf(router), '/things/garage');
    expect(core.server.count(delete), 1);
  });

  group('the tasks that name it', () {
    Map<String, Object?> task(String id, String title, {String? next, String? date, bool paused = false}) => {
      'id': id,
      'title': title,
      'paused': paused,
      'next': ?next,
      'next_date': ?date,
    };
    final tasks = [
      task('t1', 'Change the filters', next: 'today'),
      task('t2', 'Sweep', next: 'on_list_now'),
      task('t3', 'Mow', next: 'date', date: '2999-05-04'),
      task('t4', 'Paint', next: 'deadline', date: '2999-05-04'),
      task('t5', 'Tidy', next: 'any_time'),
      task('t6', 'Rake', paused: true),
    ];
    Finder inRow(String id, String words) => find.descendant(of: byId('row.task.$id'), matching: find.text(words));

    for (final (name, size) in [('phone', phone), ('computer', computer)]) {
      thingsTest('stand in the order of the server, with the words of All tasks, on the $name', size: size, (
        core,
      ) async {
        await openDrill(core, () => {..._item(), 'tasks': tasks});
        expect(linksIn(core.tester, byId('section.item.tasks')), [
          'Change the filters',
          'Sweep',
          'Mow',
          'Paint',
          'Tidy',
          'Rake',
        ]);
        expect(inRow('t1', 'Today'), findsOneWidget);
        expect(inRow('t2', 'On the list now'), findsOneWidget);
        expect(find.descendant(of: byId('row.task.t3'), matching: find.textContaining('4 May')), findsOneWidget);
        expect(find.descendant(of: byId('row.task.t4'), matching: find.textContaining('By ')), findsOneWidget);
        expect(inRow('t5', 'Any time'), findsOneWidget);
        expect(inRow('t6', 'PAUSED'), findsOneWidget);
        expect(find.text('Only the first 100 tasks are shown.'), findsNothing);
        expectWordsApart(core.tester);
      });
    }

    thingsTest('none is one quiet line, a new item has none, and more than 100 is said', (core) async {
      var now = _item();
      final router = await openDrill(core, () => now);
      expect(find.text('No task needs this item.'), findsOneWidget);
      now = {..._item(), 'tasks': tasks, 'more_tasks': true};
      core.socket.say('tasks.changed');
      await core.wait();
      expect(find.text('Only the first 100 tasks are shown.'), findsOneWidget);
      router.go('/things/items/new');
      await core.wait();
      expect(byId('section.item.tasks'), findsNothing);
    });

    thingsTest('follow a live event, and keep what is typed', (core) async {
      var now = {
        ..._item(),
        'tasks': [tasks.first],
      };
      await openDrill(core, () => now);
      await type(core, 'item.name', 'Drill 2');
      now = {
        ..._item(),
        'tasks': [task('t1', 'Change them', paused: true)],
      };
      core.socket.say('tasks.changed');
      await core.wait();
      expect(inRow('t1', 'Change them'), findsOneWidget);
      expect(inRow('t1', 'PAUSED'), findsOneWidget);
      expect(inRow('t1', 'Today'), findsNothing);
      expect(typedIn(core, 'item.name'), 'Drill 2');
    });

    thingsTest('a passed date is never said', (core) async {
      await openDrill(
        core,
        () => {
          ..._item(),
          'tasks': [task('t1', 'Mow', next: 'date', date: '2001-05-04')],
        },
      );
      expect(byId('row.task.t1'), findsOneWidget);
      expect(find.descendant(of: byId('row.task.t1'), matching: find.textContaining('May')), findsNothing);
    });

    thingsTest('stay when a move of the item is answered', (core) async {
      const put = 'PUT /api/v1/items/drill/place';
      await openDrill(core, () => {..._item(), 'tasks': tasks});
      final read = Held();
      core.server.handlers[_drill] = read.call;
      core.server.handlers[put] = (_) => json(200, {..._item(place: 'home')}..remove('tasks'));
      await press(core, 'button.item.place');
      await core.tester.tap(find.descendant(of: byId('dialog.picker'), matching: find.text('Home')).first);
      await core.wait();
      await core.tester.tap(_pickerKey('Move here'));
      await core.wait();
      await core.wait();
      expect(byId('dialog.picker'), findsNothing);
      expect(byId('row.task.t1'), findsOneWidget);
      while (read.waiting > 0) {
        read.answer(json(200, _item(place: 'home')));
        await core.wait();
      }
    });
  });

  group('the picture that a new item holds', () {
    const put = 'PUT /api/v1/items/saw/picture';
    final device = FakePictureDevice();
    setUp(() => device.next = offered());

    /// The form with a name and a picture, and Save pressed.
    Future<GoRouter> save(Core core, Handler answer, {Handler? add}) async {
      core.server.handlers[post] = add ?? (_) => json(201, saw);
      core.server.handlers['GET /api/v1/items/saw'] = (_) =>
          json(200, {...saw, 'tasks': <Object?>[], 'more_tasks': false});
      core.server.handlers[put] = answer;
      final router = await openApp(core, '/things/items/new?place=garage', me: member());
      await type(core, 'item.name', 'Saw');
      await press(core, 'button.picture.file');
      expect(byId('button.picture.remove'), findsOneWidget);
      expect(core.server.count(put), 0);
      await press(core, 'button.item.save', times: 2);
      return router;
    }

    thingsTest('is sent once, after the item, and is said meanwhile', pictures: device, size: phone, (core) async {
      final added = Held();
      final sent = Held();
      final router = await save(core, sent.call, add: added.call);
      expect(core.server.count(put), 0);
      added.answer(json(201, saw));
      await core.wait();
      await core.wait();
      expect((core.server.count(post), core.server.count(put)), (1, 1));
      final line = core.tester.getRect(find.text('Sending the picture…'));
      expect(line.bottom, lessThan(core.tester.getRect(byId('button.item.save')).top));
      expect(line.top, greaterThan(0));
      sent.answer(json(200, saw));
      await core.wait();
      await core.wait();
      expect(addressOf(router), '/things/garage?mark=saw');
    });

    for (final size in [phone, computer]) {
      thingsTest(
        'refused: the saved item opens and says why, once, in view and with the focus (${size.width})',
        pictures: device,
        size: size,
        (core) async {
          final router = await save(core, (_) => refusal(422, 'unreadable_picture'));
          await core.wait();
          expect(addressOf(router), '/things/items/saw');
          final note = find.text('Server words.');
          expect(note, findsOneWidget);
          expect(FocusManager.instance.primaryFocus?.debugLabel, 'picture note');
          expect(core.tester.getRect(note).bottom, lessThan(size.height));
          expect(core.server.count(post), 1);
          expect(router.routerDelegate.currentConfiguration.extra, isNull);
        },
      );
    }

    thingsTest('refused after the member left: the note at the top is told', pictures: device, (core) async {
      final sent = Held();
      final router = await save(core, sent.call);
      await press(core, 'link.item.cancel');
      expect(addressOf(router), '/things/garage');
      sent.answer(refusal(422, 'unreadable_picture'));
      await core.wait();
      await core.wait();
      expect(core.container.read(unsentProvider)?.name, 'Saw');
      expect(addressOf(router), '/things/garage');
    });

    thingsTest('when the item is refused, nothing of it is sent or on its way', pictures: device, (core) async {
      await save(core, (_) => json(200, saw), add: (_) => refusal(409, 'too_many_items'));
      expect(core.server.count(put), 0);
      expect(core.container.read(uploadsProvider).any, isFalse);
      expect(byId('button.picture.remove'), findsOneWidget);
    });
  });
}

/// The confirm key of the place choice, by its words.
Finder _pickerKey(String words) =>
    find.descendant(of: byId('dialog.picker'), matching: find.widgetWithText(ArcadeButton, words));
