import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/lasting.dart';
import 'package:homeganizr/core/device/window.dart';
import 'package:homeganizr/core/session/not_saved.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/features/things/places/place_orders.dart';

import '../support.dart';
import 'places/entries.dart';

/// The order of the places: what this window asked for against what the server says.
void main() {
  setUpAll(loadFonts);

  const put = 'PUT /api/v1/places/home/order';
  const add = 'POST /api/v1/places';
  const down = LogicalKeyboardKey.arrowDown;
  const up = LogicalKeyboardKey.arrowUp;
  const quiet = PlaceOrders.quiet;
  final four = [
    for (final name in ['Kitchen', 'Garage', 'Attic', 'Garden']) place(name, 'home'),
  ];
  final pool = place('Pool', 'home');

  void orderTest(String name, Future<void> Function(Core core) body) =>
      screenTest(name, size: const Size(1280, 1100), body);

  late PlacesOnServer server;
  List<String> names(Core core) => linksIn(core.tester, byId('section.tree')).skip(1).toList();
  Future<void> press(Core core, LogicalKeyboardKey key) async {
    await core.tester.sendKeyEvent(key);
    await core.tester.pump();
  }

  /// Opens Things with the keyboard on the handle of the kitchen.
  Future<void> open(Core core, {List<Map<String, Object?>>? places}) async {
    server = PlacesOnServer(core, places ?? [home, ...four]);
    core.server.handlers[put] ??= (request) => json(200, server.reorder(idsIn(request)));
    await openApp(core, '/things', me: member());
    await tabTo(core.tester, 'handle.kitchen');
  }

  orderTest('the arrows, Home and End move a place, say where it is and keep the focus; the ends go no further', (
    core,
  ) async {
    await open(core);
    saidIn(core.tester);
    await press(core, up);
    await core.wait(quiet);
    expect(core.server.count(put), 0);
    await press(core, LogicalKeyboardKey.end);
    expect(names(core), ['Garage', 'Attic', 'Garden', 'Kitchen']);
    expect(saidIn(core.tester), ['Kitchen, position 4 of 4']);
    expect(core.server.count(put), 0);
    await core.wait(quiet);
    expect(core.server.count(put), 1);
    await press(core, LogicalKeyboardKey.home);
    await core.wait(quiet);
    expect(core.server.count(put), 2);
    expect(names(core), ['Kitchen', 'Garage', 'Attic', 'Garden']);
    expect(isFocused(core.tester, 'handle.kitchen'), isTrue);
  });

  orderTest('a dropped row stays where it was dropped, and is sent', (core) async {
    await open(core);
    final drag = await core.tester.startGesture(
      core.tester.getCenter(byId('handle.kitchen')),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(0, 20));
    await drag.moveBy(const Offset(0, 50));
    await drag.up();
    await core.wait();
    expect(names(core), ['Garage', 'Kitchen', 'Attic', 'Garden']);
    await core.wait(quiet);
    expect(bodiesOf(core, put), [
      {
        'place_ids': ['garage', 'kitchen', 'attic', 'garden'],
      },
    ]);
  });

  for (final by in ['the keyboard', 'a pointer']) {
    orderTest('a room with a folded branch moves with $by, and stays folded', (core) async {
      await open(core, places: [home, ...four, place('Box', 'kitchen')]);
      expect(names(core), ['Kitchen', 'Garage', 'Attic', 'Garden']);
      if (by == 'the keyboard') {
        await press(core, down);
      } else {
        final drag = await core.tester.startGesture(
          core.tester.getCenter(byId('handle.kitchen')),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(0, 20));
        await drag.moveBy(const Offset(0, 50));
        await drag.up();
        await core.wait();
      }
      expect(names(core), ['Garage', 'Kitchen', 'Attic', 'Garden']);
      await core.wait(quiet);
      expect(bodiesOf(core, put), [
        {
          'place_ids': ['garage', 'kitchen', 'attic', 'garden'],
        },
      ]);
      expect(core.tester.getSemantics(byId('button.fold.kitchen')), isSemantics(isExpanded: false));
    });
  }

  orderTest('a held arrow key is one request with the last order', (core) async {
    await open(core);
    for (var i = 0; i < 30; i++) {
      await press(core, i % 10 < 3 || i == 29 ? down : up);
      await core.tester.pump(const Duration(milliseconds: 30));
    }
    expect(core.server.count(put), 0);
    final last = names(core);
    await core.wait(quiet);
    expect(core.server.count(put), 1);
    expect(server.all.skip(1).map((place) => place['name']), last);
  });

  orderTest('moves made during a request become one next request', (core) async {
    final held = Held();
    core.server.handlers[put] = held.call;
    await open(core);
    await press(core, down);
    await core.wait(quiet);
    expect(core.server.count(put), 1);
    for (final key in [down, down, up, down]) {
      await press(core, key);
    }
    await core.wait(quiet);
    expect(core.server.count(put), 1);
    held.answer(json(200, server.reorder(['garage', 'kitchen', 'attic', 'garden'])));
    await core.wait();
    expect(core.server.count(put), 2);
    final last = ['garage', 'attic', 'garden', 'kitchen'];
    expect(bodiesOf(core, put).last, {'place_ids': last});
    held.answer(json(200, server.reorder(last)));
    await core.wait();
    expect(names(core), ['Garage', 'Attic', 'Garden', 'Kitchen']);
    await core.wait(quiet);
    expect(core.server.count(put), 2);
  });

  orderTest('the orders of two places are both sent, one at a time', (core) async {
    const inKitchen = 'PUT /api/v1/places/kitchen/order';
    final held = Held();
    core.server.handlers[inKitchen] = held.call;
    await open(core, places: [home, four[0], place('Shed', 'kitchen'), place('Box', 'kitchen'), four[1]]);
    await core.tester.tap(byId('button.fold.kitchen'));
    await core.wait();
    await tabTo(core.tester, 'handle.shed');
    await press(core, down);
    await tabTo(core.tester, 'handle.garage');
    await press(core, up);
    await core.wait(quiet);
    expect((core.server.count(inKitchen), core.server.count(put)), (1, 0));
    held.answer(json(200, server.reorder(['box', 'shed'])));
    await core.wait();
    expect(bodiesOf(core, put), [
      {
        'place_ids': ['garage', 'kitchen'],
      },
    ]);
  });

  orderTest('an order that waits is sent at once when the screen is left', (core) async {
    await open(core);
    await press(core, down);
    await core.tester.tap(byId('link.place.garage'));
    await core.wait();
    await core.wait();
    expect(core.server.count(put), 1);
    expect(core.server.sent.lastWhere((request) => request.method == 'PUT').extra, containsPair(lastsBeyondPage, true));
  });

  coreTest(
    'and when the window is hidden',
    overrides: [
      watchWindowProvider.overrideWithValue((leaving) {
        _hide = leaving;
        return () {};
      }),
    ],
    (core) async {
      core.tester.view
        ..physicalSize = computer
        ..devicePixelRatio = 1;
      addTearDown(core.tester.view.reset);
      await open(core);
      await press(core, down);
      expect(core.server.count(put), 0);
      _hide!();
      // In the same moment: a page that closes runs nothing later.
      expect(core.server.count(put), 1);
      await core.wait();
      await core.wait(quiet);
      expect(core.server.count(put), 1);
      expect(await core.done(core.container.read(placeOrdersProvider.notifier).flush()), isTrue);
    },
  );

  orderTest('leaving Things and coming back during a request keeps one queue', (core) async {
    final held = Held();
    core.server.handlers[put] = held.call;
    await open(core);
    await press(core, down);
    await core.wait(quiet);
    await core.tester.tap(byId('link.place.garage'));
    await core.wait();
    await core.tester.tap(byId('link.path.things'));
    await core.wait();
    expect(names(core), ['Garage', 'Kitchen', 'Attic', 'Garden']);
    await tabTo(core.tester, 'handle.kitchen');
    await press(core, down);
    await core.wait(quiet);
    expect(core.server.count(put), 1);
    held.answer(json(200, server.reorder(['garage', 'kitchen', 'attic', 'garden'])));
    await core.wait();
    expect(core.server.count(put), 2);
    expect(bodiesOf(core, put).last, {
      'place_ids': ['garage', 'attic', 'kitchen', 'garden'],
    });
    held.answer(json(200, server.reorder(['garage', 'attic', 'kitchen', 'garden'])));
    await core.wait();
    expect(names(core), ['Garage', 'Attic', 'Kitchen', 'Garden']);
  });

  orderTest('sign-out sends an order that waits and waits for it at most 3 seconds; nothing is said of it', (
    core,
  ) async {
    const signOut = 'DELETE /api/v1/session';
    core.server.handlers[signOut] = (_) => noContent();
    core.server.handlers[put] = Held().call;
    await open(core);
    await press(core, down);
    final leaving = core.session.signOut();
    expect(core.server.count(put), 1);
    await core.wait(const Duration(milliseconds: 2900));
    expect(core.server.count(signOut), 0);
    await core.wait(const Duration(milliseconds: 100));
    await core.done(leaving);
    expect(core.state, isA<SignedOut>());
    expect(core.container.read(notSavedProvider), isEmpty);
    await core.wait(quiet);
    expect(core.server.count(put), 1);
  });

  orderTest('nothing of an order reaches the next session, and what waited is not sent', (core) async {
    final held = Held();
    core.server.handlers[put] = held.call;
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
    await open(core);
    await press(core, down);
    await core.wait(quiet);
    await press(core, down);
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.wait();
    expect(core.state, isA<SignedOut>());
    server.all = [home, place('Studio', 'home'), place('Loft', 'home')];
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
    await core.done(core.session.signIn(email: 'sam@example.test', password: 'x'));
    await core.wait();
    final router = await openApp(core, '/things', me: member());
    await core.wait();
    expect(addressOf(router), '/things');
    expect(names(core), ['Studio', 'Loft']);
    final reads = core.server.count(listPlaces);
    held.answer(json(200, four));
    await core.wait();
    await core.wait(quiet);
    expect(names(core), ['Studio', 'Loft']);
    expect(core.server.count(put), 1);
    expect(core.server.count(listPlaces), reads);
  });

  for (final (status, code, words) in [
    (409, 'places_changed', 'The places were changed by someone else, so the list is shown as it is now.'),
    (500, 'unavailable', 'The new order could not be saved, so the list is shown as it is now.'),
  ]) {
    orderTest('a refused order ($status) shows what the server holds; the note goes at the next read', (core) async {
      core.server.handlers[put] = (_) => refusal(status, code);
      await open(core);
      server.all = [home, ...four, pool];
      await press(core, down);
      await core.wait(quiet);
      expect(names(core), ['Kitchen', 'Garage', 'Attic', 'Garden', 'Pool']);
      expect(find.descendant(of: byId('note.order'), matching: find.text(words)), findsOneWidget);
      await server.signal();
      expect(find.text(words), findsNothing);
    });
  }

  orderTest('a refusal takes the moves that waited behind it away', (core) async {
    final held = Held();
    core.server.handlers[put] = held.call;
    await open(core);
    await press(core, down);
    await core.wait(quiet);
    await press(core, down);
    held.answer(refusal(409, 'places_changed'));
    await core.wait();
    expect(names(core), ['Kitchen', 'Garage', 'Attic', 'Garden']);
    await core.wait(quiet);
    expect(core.server.count(put), 1);
  });

  orderTest('the note about an order goes at the next move, and when a room is added', (core) async {
    core.server.handlers[put] = (_) => refusal(409, 'places_changed');
    core.server.handlers[add] = (_) => json(201, pool);
    final note = find.textContaining('changed by someone else');
    await open(core);
    await press(core, down);
    await core.wait(quiet);
    expect(note, findsOneWidget);
    await press(core, down);
    expect(note, findsNothing);
    await core.wait(quiet);
    expect(note, findsOneWidget);
    await typeIn(core.tester, 'place.new', 'Pool');
    await core.tester.tap(byId('button.place.add'));
    await core.wait();
    expect(note, findsNothing);
  });

  orderTest('when the read after it fails too: a refused order goes back, a saved one stays', (core) async {
    await open(core);
    var saves = false;
    core.server.handlers[put] = (request) {
      core.server.handlers[listPlaces] = (_) => refusal(403, 'no');
      return saves ? json(200, server.reorder(idsIn(request))) : refusal(500, 'unavailable');
    };
    await press(core, down);
    await core.wait(quiet);
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(names(core), ['Kitchen', 'Garage', 'Attic', 'Garden']);
    saves = true;
    await press(core, down);
    await core.wait(quiet);
    expect(names(core), ['Garage', 'Kitchen', 'Attic', 'Garden']);
    expect(find.textContaining('could not be saved'), findsNothing);
  });

  orderTest('a change from elsewhere during a request shows under this order; a later read wins', (core) async {
    final held = Held();
    core.server.handlers[put] = held.call;
    await open(core);
    await press(core, down);
    await core.wait(quiet);
    server.rename('garage', 'Shed');
    await server.signal();
    expect(names(core), ['Shed', 'Kitchen', 'Attic', 'Garden']);
    held.answer(json(200, four));
    // Another window has put the kitchen back on top.
    await core.wait();
    expect(names(core), ['Kitchen', 'Shed', 'Attic', 'Garden']);
  });

  orderTest('adding: busy while it is on its way, then empty with the focus, before the list is read again', (
    core,
  ) async {
    final held = Held();
    core.server.handlers[add] = held.call;
    await open(core);
    saidIn(core.tester);
    await typeIn(core.tester, 'place.new', '  Pool ');
    await core.tester.testTextInput.receiveAction(TextInputAction.done);
    await core.tester.tap(byId('button.place.add'));
    await core.wait();
    expect(bodiesOf(core, add), [
      {'parent_id': 'home', 'name': 'Pool'},
    ]);
    expect(isReadOnly(core.tester, 'place.new'), isTrue);
    expect(core.tester.getSemantics(byId('button.place.add')), isSemantics(isEnabled: false));
    core.server.handlers[listPlaces] = Held().call;
    held.answer(json(201, pool));
    await core.wait();
    expect(saidIn(core.tester), ['Pool added.']);
    expect(valueOf(core.tester, 'place.new'), '');
    expect(isFocused(core.tester, 'field.place.new'), isTrue);
    expect(core.tester.getSemantics(byId('button.place.add')), isSemantics(isEnabled: true));
  });

  for (final (status, code, words) in [
    (422, 'invalid_name', 'A place needs a name with at least one visible character, up to 40.'),
    (409, 'place_name_taken', 'Home already has a place with that name.'),
    (500, 'unavailable', 'That did not work. Try again in a moment.'),
  ]) {
    orderTest('adding, refused ($code): a note at the field, which keeps text and focus until it is changed', (
      core,
    ) async {
      core.server.handlers[add] = (_) => refusal(status, code);
      await open(core);
      await typeIn(core.tester, 'place.new', 'kitchen');
      await core.tester.testTextInput.receiveAction(TextInputAction.done);
      await core.wait();
      expect(find.descendant(of: byId('note.field.place.new'), matching: find.text(words)), findsOneWidget);
      expect(valueOf(core.tester, 'place.new'), 'kitchen');
      expect(isFocused(core.tester, 'field.place.new'), isTrue);
      await typeIn(core.tester, 'place.new', 'kitchens');
      expect(find.text(words), findsNothing);
    });
  }

  for (final (what, answer) in [
    ('the new place', () => json(201, pool)),
    ('a refusal', () => refusal(409, 'place_name_taken')),
  ]) {
    orderTest('adding: $what that comes late leaves the focus on the control that the member has gone on to', (
      core,
    ) async {
      final held = Held();
      core.server.handlers[add] = held.call;
      await open(core);
      await typeIn(core.tester, 'place.new', 'Pool');
      await core.tester.testTextInput.receiveAction(TextInputAction.done);
      await core.wait();
      await tabTo(core.tester, 'handle.kitchen');
      held.answer(answer());
      await core.wait();
      expect(isReadOnly(core.tester, 'place.new'), isFalse);
      expect(isFocused(core.tester, 'handle.kitchen'), isTrue);
    });
  }

  orderTest('adding: a name that is too long is not sent, and an accent is part of its letter', (core) async {
    core.server.handlers[add] = (_) => json(201, pool);
    await open(core);
    await typeIn(core.tester, 'place.new', 'e\u0301' * 41);
    await core.tester.tap(byId('button.place.add'));
    await core.wait();
    expect(find.textContaining('up to 40'), findsOneWidget);
    expect(core.server.count(add), 0);
    await typeIn(core.tester, 'place.new', 'e\u0301' * 40);
    await core.tester.tap(byId('button.place.add'));
    await core.wait();
    expect(bodiesOf(core, add), [
      {'parent_id': 'home', 'name': '\u00e9' * 40},
    ]);
  });

  orderTest('when the last room goes elsewhere, the focus goes from its handle to the heading', (core) async {
    await open(core, places: [home, four[0]]);
    server.all = [home];
    await server.signal();
    expect(find.text('No rooms yet'), findsOneWidget);
    expect(isFocused(core.tester, 'heading.page'), isTrue);
  });
}

void Function()? _hide;
