import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support.dart';
import '../entries.dart' as sent;
import 'editor.dart';

const _tick = 'PUT /api/v1/occurrences/o1/steps/';
const _full = 'A task holds 20 steps at most. Remove one to add another.';

Map<String, Object?> _task(List<Object?> steps, {String? open = 'o1', bool paused = false}) =>
    sent.task('Mow', id: taskId, steps: steps, open: open, paused: paused);

List<Object?> _steps(List<String> texts, {Set<String> ticked = const {}}) => [
  for (final text in texts) sent.step(text, ticked: ticked.contains(text)),
];

extension on Core {
  /// The words of the steps, from top to bottom.
  List<String> get shown => [for (final id in ids) typed('step.$id')];

  List<String> get ids {
    const row = 'row.step.';
    final rows = find.byWidgetPredicate(
      (widget) => widget is Semantics && (widget.properties.identifier?.startsWith(row) ?? false),
    );
    return [
      for (final widget in tester.widgetList<Semantics>(rows)) widget.properties.identifier!.substring(row.length),
    ];
  }

  /// The name of a control of the step that stands at this place, the first one being 1.
  String at(int place, String control) => '$control.${ids[place - 1]}';

  Future<void> add(String text) async {
    await type('step.new', text);
    await enter();
  }

  Future<void> hear(Map<String, Object?> task) async {
    server.handlers[readTask] = (_) => json(200, task);
    socket.say('tasks.changed');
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

  group('what the save says of the steps', () {
    screenTest('nothing, when they were not changed', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop'])));
      expect(core.shown, ['Hoover', 'Mop']);
      expect(await core.save(), isNot(contains('steps')));
    });

    screenTest('all of them: one that stays keeps its id, a new one has none', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop', 'Dust'])));
      await core.press(core.at(1, 'button.step.remove'));
      expect(saidIn(core.tester), contains('Hoover is no longer a step.'));
      await core.type(core.at(1, 'step'), 'Mop twice');
      await core.add('  Air the room ');
      expect(core.shown, ['Mop twice', 'Dust', 'Air the room']);
      expect(saidIn(core.tester), contains('Air the room is in the steps.'));
      expect(core.typed('step.new'), isEmpty);
      expect(core.hasFocus('step.new'), isTrue, reason: 'the next one can be written at once');
      expect((await core.save())['steps'], [
        {'id': 's-Mop', 'text': 'Mop twice'},
        {'id': 's-Dust', 'text': 'Dust'},
        {'text': 'Air the room'},
      ]);
    });

    screenTest('an empty list, when the last one was removed', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover'])));
      await core.press(core.at(1, 'button.step.remove'));
      expect((await core.save())['steps'], isEmpty);
    });

    screenTest('also the one that is written but not added, in a new task', size: tall, (core) async {
      core.server.handlers[postTask] = (_) => json(201, saved());
      await core.openEditor();
      await core.type('title', 'Mow');
      await core.add('Fuel');
      await core.type('step.new', 'Cut');
      await core.press('button.save');
      expect(core.body(postTask)['steps'], [
        {'text': 'Fuel'},
        {'text': 'Cut'},
      ]);
    });
  });

  screenTest('nothing is added from an empty line', size: tall, (core) async {
    await core.openEditor(task: _task(const []));
    await core.add('   ');
    await core.press('button.steps.add');
    expect(core.shown, isEmpty);
    expect(core.server.count(putTask), 0);
  });

  group('the order', () {
    screenTest('changes with the keys of the handle', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop', 'Dust'], ticked: {'Hoover'})));
      await tabTo(core.tester, 'handle.s-Hoover');
      await core.tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await core.settle();
      expect(core.shown, ['Mop', 'Hoover', 'Dust']);
      expect(isFocused(core.tester, 'handle.s-Hoover'), isTrue);
      expect(saidIn(core.tester), contains('Hoover, position 2 of 3'));
      expect(core.chosen(core.at(2, 'checkbox.step')), isTrue, reason: 'the tick goes with its step');
      expect((await core.save())['steps'], [
        for (final text in ['Mop', 'Hoover', 'Dust']) {'id': 's-$text', 'text': text},
      ]);
    });

    screenTest('changes by a drag', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop', 'Dust'])));
      final to = core.tester.getCenter(byId('handle.s-Mop')) - core.tester.getCenter(byId('handle.s-Dust'));
      await core.tester.timedDrag(byId('handle.s-Dust'), to, const Duration(milliseconds: 100));
      await core.settle();
      expect(core.shown, ['Hoover', 'Dust', 'Mop']);
    });
  });

  group('the focus', () {
    screenTest('goes on to the next line at Enter, and at last to the line that adds', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop'])));
      await core.type(core.at(1, 'step'), 'Hoover well');
      await core.enter();
      expect(core.hasFocus(core.at(2, 'step')), isTrue);
      await core.enter();
      expect(core.hasFocus('step.new'), isTrue);
      expect(core.server.count(putTask), 0);
    });

    screenTest('goes to the next Remove key, and from the last one to the line that adds', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop'])));
      await tabTo(core.tester, core.at(1, 'button.step.remove'));
      expect(core.tester.getSemantics(byId(core.at(1, 'button.step.remove'))).label, 'Remove Hoover');
      await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await core.settle();
      expect(core.shown, ['Mop']);
      expect(isFocused(core.tester, core.at(1, 'button.step.remove')), isTrue);
      await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await core.settle();
      expect(core.hasFocus('step.new'), isTrue);
    });
  });

  screenTest('the focus goes from Remove to Remove between a saved step and a new one', size: tall, (core) async {
    await core.openEditor(task: _task(_steps(['Hoover', 'Dust'])));
    await core.add('Mop');
    for (final left in [
      ['Dust', 'Mop'],
      ['Mop'],
    ]) {
      await tabTo(core.tester, core.at(1, 'button.step.remove'));
      await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await core.settle();
      expect(core.shown, left);
      expect(isFocused(core.tester, core.at(1, 'button.step.remove')), isTrue);
    }
  });

  screenTest('a written step is not dropped when the task is full meanwhile', size: tall, (core) async {
    await core.openEditor(task: _task(_steps([for (var i = 0; i < 19; i++) 'Step $i'])));
    await core.type('step.new', 'Mine');
    await core.hear(_task(_steps([for (var i = 0; i < 20; i++) 'Step $i'])));
    await core.press('button.save');
    expect(core.typed('step.new'), 'Mine');
    expect(core.words('note.field.step.new', _full), findsOneWidget);
    expect(core.server.count(putTask), 0);
  });

  group('a step that cannot be saved', () {
    for (final (what, text, words) in [
      ('empty', '  ', 'Write this step, or remove it.'),
      ('too long', 'é' * 121, 'A step can have 120 characters at most. Make this one shorter.'),
    ]) {
      screenTest('says so at its line when it is $what, and nothing is sent', size: tall, (core) async {
        await core.openEditor(task: _task(_steps(['Hoover', 'Mop'])));
        await core.type(core.at(2, 'step'), text);
        await core.press('button.save');
        expect(core.words(core.at(2, 'note.field.step'), words), findsOneWidget);
        expect(core.words('note.field.step.new', words), findsNothing);
        expect(core.hasFocus(core.at(2, 'step')), isTrue);
        expect(core.server.count(putTask), 0);
        await core.type(core.at(2, 'step'), 'Mop');
        expect(core.words(core.at(2, 'note.field.step'), words), findsNothing);
      });
    }

    screenTest('has the words of the server under the list', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover'])));
      await core.type(core.at(1, 'step'), 'Hoo\u0000ver');
      core.server.handlers[putTask] = (_) =>
          json(422, {'code': 'invalid_task_step', 'message': 'One of the steps has invisible characters.'});
      await core.press('button.save');
      expect(core.words('note.field.step.new', 'One of the steps has invisible characters.'), findsOneWidget);
    });
  });

  screenTest('with twenty the line that adds is off and a note says why', size: tall, (core) async {
    await core.openEditor(task: _task(_steps([for (var i = 0; i < 19; i++) 'Step $i'])));
    await core.add('The last one');
    expect(core.shown, hasLength(20));
    expect(core.words('section.task-steps', _full), findsOneWidget);
    await core.press('button.steps.add');
    expect(core.shown, hasLength(20));
    await core.press(core.at(4, 'button.step.remove'));
    expect(core.words('section.task-steps', _full), findsNothing);
    await core.add('Another');
    expect(core.shown.last, 'Another');
  });

  group('elsewhere', () {
    screenTest('they follow the task until the member changes them', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover'])));
      await core.hear(_task(_steps(['Mop', 'Hoover'])));
      expect(core.shown, ['Mop', 'Hoover']);
      await core.hear(
        _task([
          {'id': 's-Mop', 'text': 'Mop twice', 'ticked': false},
        ]),
      );
      expect(core.shown, ['Mop twice']);
      await core.add('Dust');
      await core.hear(_task(_steps(['Mop', 'Air'])));
      expect(core.shown, ['Mop twice', 'Dust']);
    });

    screenTest('a tick of somebody else shows, also when the steps were changed here', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop'])));
      await core.press(core.at(1, 'button.step.remove'));
      expect(core.chosen(core.at(1, 'checkbox.step')), isFalse);
      await core.hear(_task(_steps(['Hoover', 'Mop'], ticked: {'Mop'})));
      expect(core.shown, ['Mop']);
      expect(core.chosen(core.at(1, 'checkbox.step')), isTrue);
    });
  });

  group('a tick', () {
    screenTest('shows and is sent at once, without a save; a second press takes it away', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop'])));
      final answer = Completer<void>();
      core.server.handlers['${_tick}s-Mop'] = (_) async {
        await answer.future;
        return json(204, null);
      };
      expect(core.tester.getSemantics(byId(core.at(2, 'checkbox.step'))).label, 'Done: Mop');
      await core.press(core.at(2, 'checkbox.step'));
      expect(core.chosen(core.at(2, 'checkbox.step')), isTrue);
      expect(core.body('${_tick}s-Mop'), {'ticked': true});
      core.server.handlers[readTask] = (_) => json(200, _task(_steps(['Hoover', 'Mop'], ticked: {'Mop'})));
      answer.complete();
      await core.settle();
      expect(core.chosen(core.at(2, 'checkbox.step')), isTrue);
      core.server.handlers[readTask] = (_) => json(200, _task(_steps(['Hoover', 'Mop'])));
      await core.press(core.at(2, 'checkbox.step'));
      expect(core.chosen(core.at(2, 'checkbox.step')), isFalse);
      expect(core.body('${_tick}s-Mop'), {'ticked': false});
      expect(core.server.count(putTask), 0);
    });

    screenTest('that is refused goes, and a note says so', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover'])));
      core.server.handlers['${_tick}s-Hoover'] = (_) => json(500, {'code': 'internal', 'message': 'Oops'});
      await core.press(core.at(1, 'checkbox.step'));
      expect(core.chosen(core.at(1, 'checkbox.step')), isFalse);
      expect(core.words('note.steps.tick', 'The tick could not be saved. Try again in a moment.'), findsOneWidget);
    });

    screenTest('refused late does not speak over a newer one', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover', 'Mop'])));
      final late = Completer<void>();
      core.server.handlers['${_tick}s-Hoover'] = (_) async {
        await late.future;
        return json(500, {'code': 'internal', 'message': 'Oops'});
      };
      core.server.handlers['${_tick}s-Mop'] = (_) => json(204, null);
      await core.press(core.at(1, 'checkbox.step'));
      await core.press(core.at(2, 'checkbox.step'));
      late.complete();
      await core.settle();
      expect(core.chosen(core.at(1, 'checkbox.step')), isFalse);
      expect(core.words('note.steps.tick', 'The tick could not be saved. Try again in a moment.'), findsNothing);
    });

    screenTest('of a task that was done elsewhere needs no note: the task is read again', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover'])));
      core.server.handlers['${_tick}s-Hoover'] = (_) =>
          json(409, {'code': 'occurrence_not_open', 'message': 'Handled meanwhile.'});
      core.server.handlers[readTask] = (_) => json(200, _task(_steps(['Hoover']), open: 'o2'));
      await core.press(core.at(1, 'checkbox.step'));
      expect(core.chosen(core.at(1, 'checkbox.step')), isFalse);
      expect(find.text('Handled meanwhile.'), findsNothing);
      expect(byId(core.at(1, 'checkbox.step')), findsOneWidget, reason: 'the next occurrence can be ticked');
    });

    screenTest('has no box where nothing is open, nor on a step that is not saved yet', size: tall, (core) async {
      await core.openEditor(task: _task(_steps(['Hoover'])));
      await core.add('Mop');
      expect(byId(core.at(1, 'checkbox.step')), findsOneWidget);
      expect(byId(core.at(2, 'checkbox.step')), findsNothing);
      await core.hear(_task(_steps(['Hoover']), open: null));
      expect(byId(core.at(1, 'checkbox.step')), findsNothing);
      expect(core.shown, ['Hoover', 'Mop']);
    });
  });

  for (final language in ['en', 'fr', 'es']) {
    screenTest('they fit on a phone, in $language, and a long one is shown whole', size: tallPhone, (core) async {
      const long = 'Take the filter out, rinse it under warm water and let it dry on the rack overnight';
      await core.openEditor(task: _task(_steps(['Hoover', long])), language: language);
      expectWordsApart(core.tester, within: byId('section.task-steps'));
      final line = core.tester.renderObject<RenderBox>(
        find.descendant(of: byId(core.at(2, 'row.step')), matching: core.field(core.at(2, 'step'))),
      );
      expect(line.size.height, greaterThan(60));
      expect(core.tester.getRect(byId(core.at(2, 'row.step'))).right, lessThanOrEqualTo(375));
    });
  }
}
