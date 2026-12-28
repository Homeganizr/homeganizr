import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support.dart';
import '../tasks/entries.dart' as tasks;
import 'places/entries.dart';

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

  screenTest(
    'its tasks are those that name it, wherever else they are, the paused ones last',
    size: const Size(1280, 1600),
    (core) async {
      Map<String, Object?> task(String title, List<String> places) => {
        'id': title,
        'title': title,
        'schedule': tasks.oneOff,
        'next': 'any_time',
        'steps': const <Object?>[],
        'places': [for (final id in places) tasks.place(id)],
      };
      core.server.handlers[listPlaces] = (_) => json(200, house);
      core.server.handlers['GET /api/v1/tasks'] = (_) => json(200, {
        'today': '2026-12-02',
        'running': [
          task('Sweep', ['kitchen', 'garage']),
          task('Dust', ['cupboard']),
          task('Paint', ['garage']),
          task('Write', []),
        ],
        'paused': [
          task('Heat', ['garage', 'attic'])..remove('next'),
        ],
      });
      final router = await openApp(core, '/things/garage', me: member());
      // The page first reads the places, then the tasks.
      await core.wait();
      expect(linksIn(core.tester, byId('section.place.tasks')), ['Sweep', 'Paint', 'Heat']);
      router.go('/things/garden');
      await core.wait();
      expect(find.text('No task is at this place.'), findsOneWidget);
      router.go('/things/home');
      await core.wait();
      expect(byId('section.place.tasks'), findsNothing);
    },
  );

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
    expect(find.text('Server words.'), findsOneWidget);
    core.server.handlers[listPlaces] = (_) => json(200, house);
    await core.tester.tap(byId('button.places.retry'));
    await core.wait();
    expect(core.tester.getSemantics(byId('heading.page')).getSemanticsData().label, 'Cupboard');
  });

  void screenOf(String name, Future<void> Function(Core core, PlacesOnServer server) body) =>
      screenTest(name, size: const Size(1280, 1100), (core) async => body(core, PlacesOnServer(core)));

  Future<void> tap(Core core, String id) async {
    await core.tester.tap(byId(id));
    await core.wait();
  }

  Future<void> enter(Core core) async {
    await core.tester.testTextInput.receiveAction(TextInputAction.done);
    await core.wait();
  }

  Future<void> escape(Core core) async {
    await core.tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await core.wait();
  }

  String heading(Core core) => core.tester.getSemantics(byId('heading.page')).getSemanticsData().label;

  screenOf('adding inside sends the parent; the first place to come shows, and the last level has no form', (
    core,
    server,
  ) async {
    const add = 'POST /api/v1/places';
    core.server.handlers[add] = (_) {
      server.all = [...server.all, place('Box', 'shelf')];
      return json(201, place('Box', 'shelf'));
    };
    await openApp(core, '/things/shelf', me: member());
    await typeIn(core.tester, 'place.new', 'Box');
    await enter(core);
    expect(linksIn(core.tester, byId('section.inside')), ['Box']);
    expect(bodiesOf(core, add), [
      {'parent_id': 'shelf', 'name': 'Box'},
    ]);
    server.all = [
      home,
      for (var level = 2; level <= 10; level++) place('L$level', level == 2 ? 'home' : 'l${level - 1}'),
    ];
    final router = await openApp(core, '/things/l10', me: member());
    await server.signal();
    expect(addressOf(router), '/things/l10');
    expect(byId('field.place.new'), findsNothing);
  });

  screenOf('the places inside are put in order here too', (core, server) async {
    const put = 'PUT /api/v1/places/home/order';
    core.server.handlers[put] = (request) => json(200, server.reorder(idsIn(request)));
    await openApp(core, '/things/home', me: member());
    await tabTo(core.tester, 'handle.garden');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.home);
    await core.wait(const Duration(milliseconds: 300));
    expect(linksIn(core.tester, byId('section.inside')), ['Garden', 'Kitchen', 'Garage', 'Attic']);
    expect(core.server.count(put), 1);
  });

  group('renaming:', () {
    const patch = 'PATCH /api/v1/places/cupboard';
    Future<void> openForm(Core core) async {
      await openApp(core, '/things/cupboard', me: member());
      await tap(core, 'button.rename');
    }

    screenOf('Save pressed twice sends once; the form closes, says so, and the focus is on Rename again', (
      core,
      server,
    ) async {
      final held = Held();
      core.server.handlers[patch] = held.call;
      await openForm(core);
      saidIn(core.tester);
      expect(isFocused(core.tester, 'field.place.name'), isTrue);
      final field = core.tester.widget<EditableText>(
        find.descendant(of: byId('field.place.name'), matching: find.byType(EditableText)),
      );
      expect(field.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 8));
      await typeIn(core.tester, 'place.name', ' Locker ');
      await core.tester.tap(byId('button.place.save'));
      await core.tester.tap(byId('button.place.save'));
      await core.wait();
      expect(bodiesOf(core, patch), [
        {'name': 'Locker'},
      ]);
      // Busy: it cannot be closed.
      expect(isReadOnly(core.tester, 'place.name'), isTrue);
      for (final control in ['button.place.save', 'button.place.cancel']) {
        expect(core.tester.getSemantics(byId(control)), isSemantics(isEnabled: false), reason: control);
      }
      await escape(core);
      expect(byId('field.place.name'), findsOneWidget);
      // The name is there at once, also while the places are read again.
      core.server.handlers[listPlaces] = Held().call;
      held.answer(json(200, {...place('Cupboard', 'garage'), 'name': 'Locker'}));
      await core.wait();
      expect(heading(core), 'Locker');
      expect(saidIn(core.tester), ['Renamed to Locker.']);
      expect(isFocused(core.tester, 'button.rename'), isTrue);
    });

    screenOf('a taken name is a note that names the parent; a change elsewhere keeps what was typed; Escape closes', (
      core,
      server,
    ) async {
      core.server.handlers[patch] = (_) => refusal(409, 'place_name_taken');
      await openForm(core);
      await typeIn(core.tester, 'place.name', 'Bench');
      await enter(core);
      final note = find.descendant(
        of: byId('note.field.place.name'),
        matching: find.text('Garage already has a place with that name.'),
      );
      expect(note, findsOneWidget);
      expect(isFocused(core.tester, 'field.place.name'), isTrue);
      server.rename('cupboard', 'Elsewhere');
      await server.signal();
      expect(valueOf(core.tester, 'place.name'), 'Bench');
      await escape(core);
      expect(byId('field.place.name'), findsNothing);
      expect(isFocused(core.tester, 'button.rename'), isTrue);
      expect(heading(core), 'Elsewhere');
    });

    screenOf('the same name, and Cancel, close without a request; a name that is too long is not sent', (
      core,
      server,
    ) async {
      await openForm(core);
      await typeIn(core.tester, 'place.name', 'x' * 41);
      await tap(core, 'button.place.save');
      expect(find.textContaining('up to 40'), findsOneWidget);
      expect(isFocused(core.tester, 'field.place.name'), isTrue);
      await typeIn(core.tester, 'place.name', 'Cupboard ');
      await tap(core, 'button.place.save');
      expect(isFocused(core.tester, 'button.rename'), isTrue);
      await tap(core, 'button.rename');
      await typeIn(core.tester, 'place.name', 'Other');
      await tap(core, 'button.place.cancel');
      expect(isFocused(core.tester, 'button.rename'), isTrue);
      expect(core.server.count(patch), 0);
    });

    screenOf('a place that somebody deleted meanwhile is not an error', (core, server) async {
      core.server.handlers[patch] = (_) => refusal(404, 'place_not_found');
      await openForm(core);
      server.all = house.take(3).toList();
      await typeIn(core.tester, 'place.name', 'Locker');
      await enter(core);
      expect(gone, findsOneWidget);
    });

    screenOf('without a connection it fails into the note and keeps the text', (core, server) async {
      await openForm(core);
      await typeIn(core.tester, 'place.name', 'Shed');
      await enter(core);
      expect(find.text('That did not work. Try again in a moment.'), findsOneWidget);
      expect(valueOf(core.tester, 'place.name'), 'Shed');
      expect(isReadOnly(core.tester, 'place.name'), isFalse);
    });
  });

  group('moving:', () {
    const put = 'PUT /api/v1/places/cupboard/parent';

    Future<void> chooseKitchen(Core core) async {
      await openApp(core, '/things/cupboard', me: member());
      await tap(core, 'button.move');
      await core.tester.tap(find.text('Home').last);
      await core.wait();
      await core.tester.tap(find.text('Kitchen').last);
      await core.wait();
    }

    screenOf('it sends once, says where the place is now, and the path follows', (core, server) async {
      final held = Held();
      core.server.handlers[put] = held.call;
      await chooseKitchen(core);
      saidIn(core.tester);
      await core.tester.tap(find.text('Move here').last);
      await core.tester.tap(find.text('Move here').last);
      await core.wait();
      server.all = [for (final one in server.all) one['id'] == 'cupboard' ? place('Cupboard', 'kitchen') : one];
      held.answer(json(200, place('Cupboard', 'kitchen')));
      await core.wait();
      expect(bodiesOf(core, put), [
        {'parent_id': 'kitchen'},
      ]);
      expect(saidIn(core.tester), contains('Cupboard moved to Kitchen.'));
      expect(byId('dialog.picker'), findsNothing);
      expect(linksIn(core.tester, byId('section.path')), ['Things', 'Home', 'Kitchen']);
    });

    for (final (code, words) in [
      ('place_too_deep', 'That would make a path longer than 10 places.'),
      ('place_name_taken', 'Kitchen already has a place called Cupboard. Rename one first.'),
      ('parent_not_found', "That place isn't there any more. Choose another."),
    ]) {
      screenOf('refused ($code), the sheet stays and says why', (core, server) async {
        core.server.handlers[put] = (_) => refusal(409, code);
        await chooseKitchen(core);
        await core.tester.tap(find.text('Move here').last);
        await core.wait();
        expect(find.text(words), findsOneWidget);
        await escape(core);
        expect(find.text(words), findsNothing);
      });
    }
  });

  group('deleting:', () {
    const del = 'DELETE /api/v1/places/cupboard';
    late final question = byId('dialog.delete');
    Future<GoRouter> ask(Core core, [String path = '/things/cupboard']) async {
      final router = await openApp(core, path, me: member());
      await tap(core, 'button.delete');
      return router;
    }

    screenOf('it asks, with the focus on Keep it, which sends nothing', (core, server) async {
      await ask(core);
      expect(find.text('Delete Cupboard?'), findsOneWidget);
      expect(find.textContaining('The places inside it, its things and its tasks move up to Garage.'), findsOneWidget);
      expect(isFocused(core.tester, 'button.delete.keep'), isTrue);
      await tap(core, 'button.delete.keep');
      expect(question, findsNothing);
      expect(core.server.count(del), 0);
      expect(isFocused(core.tester, 'button.delete'), isTrue);
    });

    for (final (id, words) in [
      ('kitchen', 'Its things move up to Home. Its tasks keep going, just without this room.'),
      ('garage', 'The places inside it and its things move up to Home. Its tasks keep going, just without this room.'),
      ('shelf', 'Its things and its tasks move up to Cupboard.'),
    ]) {
      screenOf('for $id it says what happens to what is inside', (core, server) async {
        await ask(core, '/things/$id');
        expect(find.textContaining(words), findsOneWidget);
      });
    }

    screenOf('two presses send once; the page stays when a read takes the place away first, then goes up a level', (
      core,
      server,
    ) async {
      final held = Held();
      core.server.handlers[del] = held.call;
      final router = await ask(core);
      saidIn(core.tester);
      await core.tester.tap(byId('button.delete.confirm'));
      await core.tester.tap(byId('button.delete.confirm'));
      server.all = [
        for (final one in house)
          if (one['id'] == 'shelf') place('Shelf', 'garage') else if (one['id'] != 'cupboard') one,
      ];
      await server.signal();
      await escape(core);
      expect(question, findsOneWidget);
      expect(gone, findsNothing);
      core.server.handlers[listPlaces] = Held().call;
      held.answer(noContent());
      await core.wait();
      expect(question, findsNothing);
      expect(gone, findsNothing);
      expect(addressOf(router), '/things/garage');
      expect(heading(core), 'Garage');
      expect(saidIn(core.tester), ['Cupboard deleted.']);
      expect(core.server.count(del), 1);
    });

    screenOf('somebody else was faster: that is no error', (core, server) async {
      core.server.handlers[del] = (_) => refusal(404, 'place_not_found');
      final router = await ask(core);
      await tap(core, 'button.delete.confirm');
      expect(addressOf(router), '/things/garage');
    });

    screenOf('a name that would meet itself one level up is a note that names it, and nothing is asked', (
      core,
      server,
    ) async {
      server.all = [
        ...house,
        {...place('Twin', 'garage'), 'name': 'shelf'},
      ];
      await ask(core);
      expect(question, findsNothing);
      expect(
        find.descendant(
          of: byId('note.place'),
          matching: find.textContaining('Garage already has a place called Shelf'),
        ),
        findsOneWidget,
      );
      await tap(core, 'button.rename');
      expect(find.textContaining("Can't delete"), findsNothing);
    });

    screenOf('the same refusal from the server closes the dialog into the note', (core, server) async {
      core.server.handlers[del] = (_) => refusal(409, 'moved_up_name_taken');
      final router = await ask(core);
      await tap(core, 'button.delete.confirm');
      expect(question, findsNothing);
      expect(find.textContaining("Can't delete Cupboard yet. A place inside it"), findsOneWidget);
      expect(addressOf(router), '/things/cupboard');
    });

    screenOf('another failure stays in the dialog, which can still be closed', (core, server) async {
      core.server.handlers[del] = (_) => refusal(503, 'unavailable');
      await ask(core);
      await tap(core, 'button.delete.confirm');
      expect(
        find.descendant(
          of: byId('note.dialog.delete'),
          matching: find.text('That did not work. Try again in a moment.'),
        ),
        findsOneWidget,
      );
      await escape(core);
      expect(question, findsNothing);
      expect(heading(core), 'Cupboard');
    });

    screenOf('the dialog closes when the place goes elsewhere, and the way back has the focus', (core, server) async {
      await ask(core);
      server.all = house.take(3).toList();
      await server.signal();
      await core.wait();
      expect(question, findsNothing);
      expect(gone, findsOneWidget);
      expect(isFocused(core.tester, 'link.things'), isTrue);
      expect(core.server.count(del), 0);
    });
  });
}
