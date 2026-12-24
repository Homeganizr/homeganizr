import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/core/query/paged_query.dart';
import 'package:homeganizr/core/query/write.dart';
import 'package:homeganizr/design/design.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/support.dart' show byId, loadFonts;
import '../support.dart';
import 'write_example.dart';

const _list = 'GET /api/v1/places';
const _rename = 'PATCH /api/v1/places/a';
const _delete = 'DELETE /api/v1/places/a';
const _items = 'GET /api/v1/places/a/items';

Object _place(String name) => {'id': 'a', 'name': name};
ResponseBody _places(String name) => json(200, [_place(name)]);
Object _row(String id) => {'id': id, 'place_id': 'a', 'name': id};

void main() {
  setUpAll(loadFonts);

  /// Signed in, with the place "Old" read.
  Future<PlaceWrites> open(Core core) async {
    core.server.handlers[_list] = (_) => _places('Old');
    await core.open(me: member());
    core.socket.hello();
    core
      ..show(householdPlacesProvider)
      ..show(placeChangesProvider);
    await core.wait();
    return core.container.read(placeWritesProvider);
  }

  String? shown(Core core) => core.container
      .read(householdPlacesProvider)
      .withChanges(core.container.read(placeChangesProvider))
      .data
      ?.find('a')
      ?.name;

  group('a write', () {
    coreTest('gives the data back and reads again', (core) async {
      final writes = await open(core);
      core.server.handlers[_rename] = (_) => json(200, _place('New'));
      final reads = core.server.count(_list);
      final outcome = await core.done(writes.rename('a', 'New'));
      await core.wait();
      expect((outcome as Done<Place>).data.name, 'New');
      expect(core.server.count(_list), reads + 1);
    });

    coreTest('a refusal has the server\'s words, and reads again too', (core) async {
      final writes = await open(core);
      core.server.handlers[_rename] = (_) =>
          json(409, {'code': 'place_name_taken', 'message': 'Taken.', 'field': 'name'});
      final reads = core.server.count(_list);
      final refused = await core.done(writes.rename('a', 'New')) as Refused<Place>;
      await core.wait();
      expect((refused.words, refused.status, refused.code, refused.field), ('Taken.', 409, 'place_name_taken', 'name'));
      expect(core.server.count(_list), reads + 1);
    });

    coreTest('one that the app gives up is refused without words, and is no fault', (core) async {
      await open(core);
      final messages = <String?>[];
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) => messages.add(message);
      try {
        final cancel = CancelToken();
        core.server.handlers[_rename] = Held().call;
        final giveUp = Provider(
          (ref) => write(
            ref,
            (api) => api.places.renamePlace(
              placeId: 'a',
              body: RenamePlaceRequest(name: PlaceName('New')),
              cancelToken: cancel,
            ),
            after: (_) {},
          ),
        );
        final outcome = core.container.read(giveUp);
        await core.wait();
        cancel.cancel();
        expect((await core.done(outcome) as Refused<Place>).words, isNull);
        expect(messages, isEmpty);
      } finally {
        debugPrint = print;
      }
    });

    coreTest('a server that is busy speaks for itself only when the write asks for its words', (core) async {
      await open(core);
      core.server.handlers[_delete] = (_) => refusal(503, 'unavailable');
      Future<String?> words({required bool busyWords}) async {
        final write = Provider<Future<Outcome<void>>>(
          (ref) => writeDelete(
            ref,
            (api) => api.places.deletePlace(placeId: 'a'),
            after: () {},
            busyWords: busyWords,
          ),
        );
        return (await core.done(core.container.read(write)) as Refused<void>).words;
      }

      expect(await words(busyWords: false), isNull);
      expect(await words(busyWords: true), 'Server words.');
      core.server.handlers[_delete] = (_) => refusal(500, 'internal');
      expect(await words(busyWords: true), isNull);
    });

    coreTest('a failure of the server or of the connection has no words', (core) async {
      final writes = await open(core);
      core.server.handlers[_rename] = (_) => refusal(500, 'internal');
      expect((await core.done(writes.rename('a', 'New')) as Refused<Place>).words, isNull);
      core.server.handlers.remove(_rename);
      expect((await core.done(writes.rename('a', 'New')) as Refused<Place>).words, isNull);
    });

    coreTest('"not found" on a delete counts as done, another refusal does not', (core) async {
      final writes = await open(core);
      core.server.handlers[_delete] = (_) => refusal(404, 'place_not_found');
      expect(await core.done(writes.delete('a')), isA<Done<void>>());
      core.server.handlers[_delete] = (_) => refusal(409, 'place_has_items');
      expect(await core.done(writes.delete('a')), isA<Refused<void>>());
    });

    coreTest('an answer to an ended session is dropped, and nothing is read or shown', (core) async {
      final writes = await open(core);
      final held = Held();
      core.server.handlers[_rename] = held.call;
      core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
      final first = writes.rename('a', 'New');
      final second = writes.rename('a', 'Newer');
      await core.wait();
      await core.done(core.session.signOut());
      final reads = core.server.count(_list);
      held.answer(json(200, _place('New')));
      expect(await core.done(first), isA<Dropped<Place>>());
      expect(await core.done(second), isA<Dropped<Place>>());
      expect(core.server.count(_list), reads);
      expect(core.server.count(_rename), 1);
      expect(core.container.read(placeChangesProvider), isEmpty);
    });
  });

  group('a change shown before the answer', () {
    coreTest('stays until a read that started after the answer has landed', (core) async {
      final writes = await open(core);
      final writing = Held();
      final reading = Held();
      core.server.handlers[_rename] = writing.call;
      core.server.handlers[_list] = reading.call;
      final outcome = writes.rename('a', 'New');
      expect(shown(core), 'New');
      expect(core.container.read(householdPlacesProvider).data!.find('a')!.name, 'Old');

      // A read that starts before the answer, and lands before it.
      core.socket.say('places.changed');
      await core.wait();
      reading.answer(_places('Old'));
      await core.wait();
      expect(shown(core), 'New');

      writing.answer(json(200, _place('New')));
      await core.done(outcome);
      await core.wait();
      expect(shown(core), 'New');

      // A failed read removes nothing.
      reading.answer(refusal(422, 'no'));
      await core.wait();
      expect(shown(core), 'New');

      core.socket.say('places.changed');
      await core.wait();
      reading.answer(_places('From the server'));
      await core.wait();
      expect(shown(core), 'From the server');
    });

    coreTest('goes at once when it is refused', (core) async {
      final writes = await open(core);
      final reading = Held();
      core.server.handlers[_list] = reading.call;
      core.server.handlers[_rename] = (_) => refusal(409, 'place_name_taken');
      final outcome = writes.rename('a', 'New');
      expect(shown(core), 'New');
      await core.done(outcome);
      expect(shown(core), 'Old');
    });

    coreTest('one that is not sent yet lies over each read, until its owner takes it back', (core) async {
      await open(core);
      final changes = core.container.read(placeChangesProvider.notifier);
      final laid = changes.lay('a', (tree) => PlaceTree([for (final p in tree.all) p.copyWith(name: '${p.name}!')]));
      expect(shown(core), 'Old!');
      core.server.handlers[_list] = (_) => _places('Newer');
      core.socket.say('places.changed');
      await core.wait();
      expect(shown(core), 'Newer!');
      laid.takeBack();
      expect(shown(core), 'Newer');
      expect(changes.lay('a', (tree) => tree).turn, isNull);
    });

    coreTest('a second one takes the place of the first, and is sent after it', (core) async {
      final writes = await open(core);
      final held = Held();
      core.server.handlers[_rename] = held.call;
      final first = writes.rename('a', 'First');
      final second = writes.rename('a', 'Second');
      await core.wait();
      expect(shown(core), 'Second');
      expect(core.server.count(_rename), 1);
      held.answer(refusal(409, 'place_name_taken'));
      await core.done(first);
      await core.wait();
      expect(shown(core), 'Second');
      expect(core.server.count(_rename), 2);
      core.server.handlers[_list] = (_) => _places('Second');
      held.answer(json(200, _place('Second')));
      await core.done(second);
      await core.wait();
      expect(shown(core), 'Second');
    });
  });

  group('a form', () {
    /// The form alone, until [here] is false.
    Future<({List<String> ends, ValueNotifier<bool> here})> openForm(Core core) async {
      await open(core);
      final ends = <String>[];
      final here = ValueNotifier(true);
      addTearDown(here.dispose);
      await core.tester.pumpWidget(
        UncontrolledProviderScope(
          container: core.container,
          child: MaterialApp(
            theme: arcadeTheme(),
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: here,
                builder: (context, isHere, _) => isHere
                    ? PlaceForm(
                        place: const Place(id: 'a', name: 'Old'),
                        onSaved: () => ends.add('saved'),
                        onDeleted: () => ends.add('deleted'),
                      )
                    : const SizedBox(),
              ),
            ),
          ),
        ),
      );
      addTearDown(() => core.tester.pumpWidget(const SizedBox()));
      return (ends: ends, here: here);
    }

    bool hasFocus(Core core) => core.tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus;

    coreTest('two presses send once; a refusal stands at its field and goes when the field changes', (core) async {
      final form = await openForm(core);
      final held = Held();
      core.server.handlers[_rename] = held.call;
      await core.tester.tap(byId('button.save'));
      await core.tester.tap(byId('button.save'));
      await core.wait();
      expect(core.server.count(_rename), 1);
      expect(core.tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
      held.answer(refusal(409, 'place_name_taken'));
      await core.wait();
      expect(find.descendant(of: byId('note.field.name'), matching: find.text('Server words.')), findsOneWidget);
      expect(hasFocus(core), isTrue);

      await core.tester.enterText(find.byType(TextField), 'New');
      await core.wait();
      expect(find.text('Server words.'), findsNothing);

      await core.tester.testTextInput.receiveAction(TextInputAction.done);
      await core.wait();
      expect(hasFocus(core), isTrue);
      held.answer(json(200, _place('New')));
      await core.wait();
      expect(form.ends, ['saved']);
    });

    coreTest('what belongs to no field stands by the Save key', (core) async {
      await openForm(core);
      core.server.handlers[_rename] = (_) => refusal(500, 'internal');
      await core.tester.tap(byId('button.save'));
      await core.wait();
      expect(find.descendant(of: byId('note.save'), matching: find.text('It was not saved.')), findsOneWidget);
    });

    coreTest('a refused delete keeps the dialog and says so; a done one closes it', (core) async {
      final form = await openForm(core);
      core.server.handlers[_delete] = (_) => refusal(409, 'place_has_items');
      await core.tester.tap(byId('button.delete'));
      await core.wait();
      await core.tester.tap(byId('button.delete.confirm'));
      await core.wait();
      expect(find.descendant(of: byId('dialog.delete'), matching: find.text('Server words.')), findsOneWidget);
      core.server.handlers[_delete] = (_) => noContent();
      await core.tester.tap(byId('button.delete.confirm'));
      await core.wait();
      expect(byId('dialog.delete'), findsNothing);
      expect(form.ends, ['deleted']);
    });

    coreTest('a dialog closes when its subject has gone, but not before the answer', (core) async {
      final form = await openForm(core);
      final held = Held();
      core.server.handlers[_delete] = held.call;
      await core.tester.tap(byId('button.delete'));
      await core.wait();
      await core.tester.tap(byId('button.delete.confirm'));
      await core.wait();
      form.here.value = false;
      await core.wait();
      expect(byId('dialog.delete'), findsOneWidget);
      held.answer(refusal(409, 'place_has_items'));
      await core.wait();
      expect(byId('dialog.delete'), findsNothing);

      form.here.value = true;
      await core.wait();
      await core.tester.tap(byId('button.delete'));
      await core.wait();
      expect(byId('dialog.delete'), findsOneWidget);
      form.here.value = false;
      await core.wait();
      expect(byId('dialog.delete'), findsNothing);
    });
  });

  group('a list that loads more', () {
    /// Three pages of one row. [refuse] makes one page fail.
    ResponseBody page(RequestOptions request, {String? refuse}) {
      final cursor = request.queryParameters['cursor'] as String?;
      if (cursor == refuse && refuse != null) return refusal(422, 'no');
      return switch (cursor) {
        null => json(200, {
          'items': [_row('1')],
          'next_cursor': 'two',
        }),
        // "1" comes again: the list changed between the pages.
        'two' => json(200, {
          'items': [_row('1'), _row('2')],
          'next_cursor': 'three',
        }),
        _ => json(200, {
          'items': [_row('3')],
        }),
      };
    }

    String ids(Answer<Pages<ItemRow>> answer) => [for (final row in answer.data!.rows) row.id].join(' ');

    coreTest('joins the pages, and a live change reads as many again', (core) async {
      core.server.handlers[_items] = page;
      await open(core);
      final items = core.show(placeItemsProvider('a'));
      final list = core.container.read(placeItemsProvider('a').notifier);
      await core.wait();
      expect((ids(items.read()), items.read().data!.hasMore), ('1', true));

      list
        ..more()
        ..more();
      expect(items.read().moreBusy, isTrue);
      await core.wait();
      expect((ids(items.read()), items.read().moreBusy), ('1 2', false));

      final asked = core.server.count(_items);
      core.socket.say('items.changed');
      expect(items.read().moreBusy, isFalse);
      await core.wait();
      expect(ids(items.read()), '1 2');
      expect(core.server.count(_items), asked + 2);

      list.more();
      await core.wait();
      expect((ids(items.read()), items.read().data!.hasMore), ('1 2 3', false));
    });

    coreTest('a failure of the next page is its own, and the key tries again', (core) async {
      core.server.handlers[_items] = (request) => page(request, refuse: 'two');
      await open(core);
      final items = core.show(placeItemsProvider('a'));
      final list = core.container.read(placeItemsProvider('a').notifier);
      await core.wait();
      list.more();
      expect(items.read().moreFailed, isFalse);
      await core.wait();
      expect((ids(items.read()), items.read().moreFailed, items.read().moreBusy), ('1', true, false));

      core.server.handlers[_items] = page;
      list.more();
      expect((items.read().moreFailed, items.read().moreBusy), (true, true));
      await core.wait();
      expect((ids(items.read()), items.read().moreFailed), ('1 2', false));
    });
  });
}
