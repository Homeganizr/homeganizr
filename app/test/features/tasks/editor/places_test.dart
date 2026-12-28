import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support.dart';
import '../entries.dart' as sent;
import 'editor.dart';

const _full = 'A task holds 10 places at most. Remove one to choose another.';

Map<String, Object?> _task(List<String> places) => sent.task('Mow', id: taskId, places: places);

extension on Core {
  Future<void> openChoice() async {
    await press('button.places.choose');
    await wait(const Duration(seconds: 1));
  }

  Future<void> confirm() async {
    await press('button.picker.confirm');
    await wait(const Duration(seconds: 1));
  }

  /// The places on the field, from top to bottom.
  List<String> get shown {
    final rows = [
      for (final place in places)
        if (byId('row.task-place.${place['id']}').evaluate().isNotEmpty) place['id']!,
    ];
    double top(String id) => tester.getTopLeft(byId('row.task-place.$id')).dy;
    return rows..sort((a, b) => top(a).compareTo(top(b)));
  }

  /// Somebody else did something: the household has [task] and [places] now.
  Future<void> hear(String event, {Map<String, Object?>? task, List<Map<String, Object?>>? places}) async {
    if (task != null) server.handlers[readTask] = (_) => json(200, task);
    if (places != null) server.handlers[readPlaces] = (_) => json(200, places);
    socket.say(event);
    await settle();
  }

  Future<Map<String, Object?>> save() async {
    server.handlers[putTask] = (_) => json(200, saved());
    await press('button.save');
    return body(putTask);
  }
}

void main() {
  setUpAll(loadFonts);

  screenTest('each place says where it is, in the order that was chosen', size: tall, (core) async {
    await core.openEditor(task: _task(['sink', 'garage']));
    expect(core.shown, ['sink', 'garage']);
    expect(core.words('row.task-place.sink', 'Under the sink'), findsOneWidget);
    expect(core.words('row.task-place.sink', 'Home › Kitchen'), findsOneWidget);
    expect(core.words('row.task-place.garage', 'Home'), findsOneWidget);
    expect(core.words('section.task-places', _full), findsNothing);
  });

  group('what the save says of the places', () {
    screenTest('nothing, when they were not changed or were put back', size: tall, (core) async {
      await core.openEditor(task: _task(['garage']));
      await core.press('button.task-place.remove.garage');
      expect(core.shown, isEmpty);
      await core.openChoice();
      await core.press('button.picker.place.garage');
      await core.confirm();
      expect(core.shown, ['garage']);
      expect(await core.save(), isNot(contains('place_ids')));
    });

    screenTest('all of them, when one was added; the choice opens beside the last one', size: tall, (core) async {
      await core.openEditor(task: _task(['garage', 'sink']));
      await core.press('button.task-place.remove.garage');
      await core.pressTwice('button.places.choose');
      await core.wait(const Duration(seconds: 1));
      expect(byId('button.picker.place.sink'), findsOneWidget, reason: 'it is open at the kitchen');
      await core.confirm();
      expect(byId('dialog.picker'), findsNothing, reason: 'two presses open one sheet');
      expect(core.placeHasFocus, isTrue);
      expect(core.shown, ['sink', 'kitchen']);
      expect(saidIn(core.tester), contains('Kitchen is on the task.'));
      expect((await core.save())['place_ids'], ['sink', 'kitchen']);
    });

    screenTest('an empty list, when the last one was taken off', size: tall, (core) async {
      await core.openEditor(task: _task(['garage']));
      await core.press('button.task-place.remove.garage');
      expect(saidIn(core.tester), contains('Garage is off the task.'));
      expect((await core.save())['place_ids'], isEmpty);
    });
  });

  screenTest('the focus goes to the next Remove key, and from the last one to the key that chooses', size: tall, (
    core,
  ) async {
    await core.openEditor(task: _task(['kitchen', 'garage']));
    await tabTo(core.tester, 'button.task-place.remove.kitchen');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.settle();
    expect(core.shown, ['garage']);
    expect(isFocused(core.tester, 'button.task-place.remove.garage'), isTrue);
    expect(core.tester.getSemantics(byId('button.task-place.remove.garage')).label, 'Take Garage off the task');
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.settle();
    expect(isFocused(core.tester, 'button.places.choose'), isTrue);
  });

  screenTest('Home and a place that is on the task cannot be chosen, and Cancel changes nothing', size: tall, (
    core,
  ) async {
    await core.openEditor(task: _task(['garage']));
    await core.openChoice();
    expect(find.text('Open a place to choose it.'), findsOneWidget);
    await core.press('button.picker.confirm');
    expect(byId('dialog.picker'), findsOneWidget);
    expect(find.text('Chosen'), findsOneWidget);
    await core.press('button.picker.place.garage');
    await core.press('button.picker.confirm');
    expect(byId('dialog.picker'), findsOneWidget);
    await core.type('picker.find', 'kit');
    await core.enter();
    await core.press('button.picker.cancel');
    await core.wait(const Duration(seconds: 1));
    expect(core.shown, ['garage']);
    expect(core.placeHasFocus, isTrue);
    expect(core.server.count(putTask), 0);
  });

  screenTest('they follow the task until the member changes them', size: tall, (core) async {
    await core.openEditor(task: _task(['kitchen']));
    await core.hear('tasks.changed', task: _task(['garage', 'kitchen']));
    expect(core.shown, ['garage', 'kitchen']);
    await core.press('button.task-place.remove.garage');
    await core.hear('tasks.changed', task: _task(['garage', 'sink']));
    expect(core.shown, ['kitchen']);
    expect((await core.save())['place_ids'], ['kitchen']);
  });

  screenTest('one that is deleted elsewhere leaves the list, and the save does not speak of it', size: tall, (
    core,
  ) async {
    await core.openEditor(task: _task(['kitchen', 'garage']));
    await core.hear('places.changed', places: [places.first, places.last]);
    expect(core.shown, ['garage']);
    expect(await core.save(), isNot(contains('place_ids')));
  });

  screenTest('with ten the key is off and a line says why; removing one turns it on', size: tall, (core) async {
    final desks = [
      for (var i = 0; i < 10; i++) {'id': 'desk$i', 'name': 'Desk $i', 'parent_id': 'home'},
    ];
    core.server.handlers[readPlaces] = (_) => json(200, [...places, ...desks]);
    await core.openEditor(task: _task([for (final desk in desks) desk['id']!]));
    expect(core.words('section.task-places', _full), findsOneWidget);
    await core.openChoice();
    expect(byId('dialog.picker'), findsNothing);
    await core.press('button.task-place.remove.desk3');
    expect(core.words('section.task-places', _full), findsNothing);
    await core.openChoice();
    expect(byId('dialog.picker'), findsOneWidget);
  });

  for (final language in ['en', 'fr', 'es']) {
    screenTest('they fit on a phone, in $language', size: tallPhone, (core) async {
      await core.openEditor(task: _task(['kitchen', 'sink', 'garage']), language: language);
      expect(core.shown, hasLength(3));
      expectWordsApart(core.tester, within: byId('section.task-places'));
    });
  }
}
