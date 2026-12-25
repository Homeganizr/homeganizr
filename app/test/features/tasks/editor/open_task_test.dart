import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support.dart';
import '../entries.dart' as sent;
import 'editor.dart';

final _mow = sent.task(
  'Mow',
  id: taskId,
  notes: 'Front',
  schedule: sent.afterCompletion(2, 'weeks'),
  policy: 'staysUntilHandled',
  assignee: 'alex',
  place: 'kitchen',
  doneBefore: [
    {'date': '2026-11-20', 'member_id': 'sam'},
    {'date': '2026-11-06', 'member_id': 'gone'},
  ],
);

final _mowOnNow = {...sent.entry('Mow'), 'task_id': taskId};

void main() {
  setUpAll(loadFonts);

  for (final (size, name) in [(tallPhone, 'phone'), (tall, 'computer')]) {
    for (final language in ['en', 'fr', 'es']) {
      screenTest('a task fits on the $name, in $language', size: size, (core) async {
        await core.openEditor(task: _mow, language: language);
        expect(byId('section.life'), findsOneWidget);
        expectWordsApart(core.tester);
      });
    }
  }

  screenTest('it opens as it is, and goes back as it was when nothing is touched', size: tall, (core) async {
    core.server.handlers[putTask] = (_) => json(200, saved());
    await core.openEditor(task: _mow);
    expect(core.heading, 'Mow');
    expect((core.typed('title'), core.typed('notes'), core.typed('every')), ('Mow', 'Front', '2'));
    expect(core.words('section.history', 'Sam'), findsOneWidget);
    expect(core.words('section.history', 'Former member'), findsOneWidget);
    await core.press('button.save');
    expect(core.body(putTask), {
      'title': 'Mow',
      'notes': 'Front',
      'schedule': sent.afterCompletion(2, 'weeks'),
      'miss_policy': 'staysUntilHandled',
      'assignee_id': 'alex',
    }, reason: 'an untouched place is not sent');
  });

  screenTest('on a phone the heading keeps the focus when the keys come with the form', size: phone, (core) async {
    final answer = Held();
    core.server.handlers[readTask] = answer.call;
    await core.openEditor(id: taskId);
    final focused = FocusManager.instance.primaryFocus;
    expect(focused?.debugLabel, 'heading of the screen');
    answer.answer(json(200, _mow));
    await core.settle();
    expect(byId('button.save'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, focused);
  });

  screenTest('what is typed is never replaced by a change from elsewhere', size: tall, (core) async {
    core.server.handlers[putTask] = (_) => json(200, saved());
    await core.openEditor(task: _mow);
    await core.type('title', 'Mow the lawn');
    core.server.handlers[readTask] = (_) => json(200, {..._mow, 'title': 'Elsewhere', 'notes': 'Theirs'});
    core.socket.say('tasks.changed');
    await core.settle();
    expect(core.server.count(readTask), 2);
    expect(core.heading, 'Elsewhere');
    expect(core.hasFocus('title'), isTrue);
    expect((core.typed('title'), core.typed('notes')), ('Mow the lawn', 'Theirs'));
    await core.press('button.save');
    expect((core.body(putTask)['title'], core.body(putTask)['notes']), ('Mow the lawn', 'Theirs'));
  });

  group('a change from elsewhere', () {
    final before = sent.task('Mow', id: taskId, assignee: 'sam');
    final after = sent.task(
      'Rake',
      id: taskId,
      assignee: 'alex',
      schedule: const {
        'kind': 'oneOff',
        'when': {'mode': 'scheduledDay', 'date': '2026-12-20'},
      },
    );

    Future<void> arrive(Core core, Map<String, Object?> task) async {
      core.server.handlers[readTask] = (_) => json(200, task);
      core.socket.say('tasks.changed');
      await core.settle();
    }

    screenTest('shows in the fields that were not changed, and Save keeps it', size: tall, (core) async {
      core.server.handlers[putTask] = (_) => json(200, saved());
      await core.openEditor(task: before);
      await arrive(core, after);
      expect(core.typed('title'), 'Rake');
      expect(core.typed('date'), contains('20'));
      expect(core.chosen('choice.person.alex'), isTrue);
      await core.type('notes', 'Back door');
      await core.press('button.save');
      expect(core.body(putTask), {
        'title': 'Rake',
        'notes': 'Back door',
        'schedule': after['schedule'],
        'miss_policy': 'staysUntilHandled',
        'assignee_id': 'alex',
      });
    });

    screenTest('does not replace a field that both changed', size: tall, (core) async {
      core.server.handlers[putTask] = (_) => json(200, saved());
      await core.openEditor(task: before);
      await core.type('title', 'Sweep');
      await core.press('choice.person.');
      await arrive(core, after);
      expect(core.typed('title'), 'Sweep');
      expect(core.chosen('choice.person.'), isTrue);
      await core.press('button.save');
      expect(core.body(putTask), {'title': 'Sweep', 'schedule': after['schedule'], 'miss_policy': 'staysUntilHandled'});
    });
  });

  group('the place', () {
    screenTest('follows the task until the member chooses one', size: tall, (core) async {
      core.server.handlers[putTask] = (_) => json(200, saved());
      await core.openEditor(task: _mow);
      core.server.handlers[readTask] = (_) => json(200, {..._mow, 'place_id': 'garage'});
      core.socket.say('tasks.changed');
      await core.settle();
      expect(core.words('button.place', 'Home › Garage'), findsOneWidget);
      await core.pressTwice('button.place');
      await core.wait(const Duration(seconds: 1));
      await core.press('button.picker.path.home');
      await core.press('button.picker.place.kitchen');
      await core.press('button.picker.place.sink');
      await core.press('button.picker.confirm');
      await core.wait(const Duration(seconds: 1));
      expect(byId('dialog.picker'), findsNothing, reason: 'two presses open one sheet');
      expect(core.placeHasFocus, isTrue);
      core.server.handlers[readTask] = (_) => json(200, _mow);
      core.socket.say('tasks.changed');
      await core.settle();
      expect(core.words('button.place', 'Home › Kitchen › Under the sink'), findsOneWidget);
      await core.press('button.save');
      expect(core.body(putTask)['place_id'], 'sink');
    });

    screenTest('that is deleted elsewhere is No place', size: tall, (core) async {
      core.server.handlers[putTask] = (_) => json(200, saved());
      await core.openEditor(task: _mow);
      core.server.handlers[readPlaces] = (_) => json(200, [places.first, places.last]);
      core.socket.say('places.changed');
      await core.settle();
      expect(core.words('button.place', 'No place'), findsOneWidget);
      await core.press('button.save');
      expect(core.body(putTask).containsKey('place_id'), isFalse);
    });

    screenTest('Cancel in the choice changes nothing, and nothing in it saves the task', size: tall, (core) async {
      await core.openEditor(task: _mow);
      await core.press('button.place');
      await core.wait(const Duration(seconds: 1));
      await core.type('picker.find', 'gar');
      await core.enter();
      await core.press('button.picker.cancel');
      await core.wait(const Duration(seconds: 1));
      expect(core.words('button.place', 'Home › Kitchen'), findsOneWidget);
      expect(core.placeHasFocus, isTrue);
      expect(core.server.count(putTask), 0);
    });

    screenTest('No place is said to the server', size: tall, (core) async {
      core.server.handlers[putTask] = (_) => json(200, saved());
      await core.openEditor(task: _mow);
      await core.press('button.place');
      await core.wait(const Duration(seconds: 1));
      await core.press('button.picker.path.home');
      await core.press('button.picker.confirm');
      await core.wait(const Duration(seconds: 1));
      await core.press('button.save');
      expect(core.body(putTask)['no_place'], isTrue);
    });
  });

  screenTest('a person who has left is Nobody, and that is saved', size: tall, (core) async {
    core.server.handlers[putTask] = (_) => json(200, saved());
    await core.openEditor(task: _mow);
    core.server.handlers[readMembers] = (_) => json(200, [members.first]);
    core.socket.say('members.changed');
    await core.settle();
    expect(core.chosen('choice.person.'), isTrue);
    await core.press('button.save');
    expect(core.body(putTask).containsKey('assignee_id'), isFalse);
  });

  group('a task that is not here', () {
    screenTest('leads to Now, with the filter only', size: tall, (core) async {
      core.server.handlers[readTask] = (_) => refusal(404, 'task_not_found');
      final router = await core.openEditor(id: taskId, from: '/tasks?who=none&q=mow');
      expect(find.text("This task isn't here any more."), findsOneWidget);
      expect(byId('button.save'), findsNothing);
      await core.press('link.now');
      expect(addressOf(router), '/now?who=none');
    });

    screenTest('nothing is asked for an address that names none', size: tall, (core) async {
      await core.openEditor(id: 'nonsense');
      expect(find.text("This task isn't here any more."), findsOneWidget);
      expect(core.server.requests.where((request) => request.contains('/tasks/')), isEmpty);
    });
  });

  screenTest('a failed read: two presses on Try again read once, and only what failed', size: tall, (core) async {
    core.server.handlers[readTask] = (_) => refusal(500, 'internal');
    await core.openEditor(id: taskId);
    await core.giveUp();
    expect(find.text('The task could not be loaded.'), findsOneWidget);
    final (tasks, lists) = (core.server.count(readTask), core.server.count(readPlaces));
    final answer = Held();
    core.server.handlers[readTask] = answer.call;
    await core.pressTwice('button.editor.retry');
    expect((core.server.count(readTask), core.server.count(readPlaces)), (tasks + 1, lists));
    answer.answer(json(200, _mow));
    await core.settle();
    expect(core.typed('title'), 'Mow');
  });

  screenTest('a series that has ended says so, and speaks of no next one', size: tall, (core) async {
    const note = 'First due 2 December. Done early or late, the next one moves with it.';
    core.server.handlers[previewPlain] = (_) => json(200, sent.preview('Every 2 weeks.', note: note, dates: []));
    await core.openEditor(task: _mow);
    expect(find.text('Every 2 weeks.'), findsOneWidget);
    expect(find.text('Then it ends.'), findsOneWidget);
    expect(find.text(note), findsNothing);
  });

  group('pause', () {
    const pause = 'POST /api/v1/tasks/$taskId/pause';

    screenTest('acts at once, once, and leaves what is typed', size: tall, (core) async {
      final answer = Held();
      core.server.handlers[pause] = answer.call;
      await core.openEditor(task: _mow);
      await core.type('title', 'Typed');
      await core.pressTwice('toggle.paused');
      expect(core.server.count(pause), 1);
      expect(core.chosen('toggle.paused'), isTrue);
      final read = Held();
      core.server.handlers[readTask] = read.call;
      answer.answer(json(200, saved(paused: true)));
      await core.settle();
      expect(core.chosen('toggle.paused'), isTrue, reason: 'before the next read has landed');
      read.answer(json(200, {..._mow, 'paused': true}));
      await core.settle();
      expect(core.chosen('toggle.paused'), isTrue);
      expect(core.typed('title'), 'Typed');
      expect(core.server.count(putTask), 0);
    });

    screenTest('its answer stands over a read that came while it was on its way', size: tall, (core) async {
      final answer = Held();
      core.server.handlers[pause] = answer.call;
      await core.openEditor(task: _mow);
      await core.press('toggle.paused');
      // The server read the task before it paused it.
      core.socket.say('tasks.changed');
      await core.settle();
      expect(core.server.count(readTask), 2);
      final read = Held();
      core.server.handlers[readTask] = read.call;
      answer.answer(json(200, saved(paused: true)));
      await core.settle();
      expect(core.chosen('toggle.paused'), isTrue, reason: 'before the next read has landed');
      read.answer(json(200, {..._mow, 'paused': true}));
      await core.settle();
      expect(core.chosen('toggle.paused'), isTrue);
    });

    for (final (status, code) in [(409, 'other'), (503, 'unavailable')]) {
      screenTest('a refusal ($code) puts the switch back and says why', size: tall, (core) async {
        core.server.handlers[pause] = (_) => refusal(status, code);
        await core.openEditor(task: _mow);
        await core.press('toggle.paused');
        expect(core.chosen('toggle.paused'), isFalse);
        expect(core.words('note.paused', 'Server words.'), findsOneWidget);
      });
    }

    screenTest('a pause from elsewhere shows', size: tall, (core) async {
      await core.openEditor(task: _mow);
      core.server.handlers[readTask] = (_) => json(200, {..._mow, 'paused': true});
      core.socket.say('tasks.changed');
      await core.settle();
      expect(core.chosen('toggle.paused'), isTrue);
    });

    screenTest('a one-off task has none', size: tall, (core) async {
      await core.openEditor(task: sent.task('Mow', id: taskId));
      expect(byId('toggle.paused'), findsNothing);
      expect(byId('button.delete'), findsOneWidget);
    });
  });

  screenTest('a schedule that this build does not know is not shown, and goes back as it came', size: tall, (
    core,
  ) async {
    const schedule = {'kind': 'moonPhase', 'phase': 'full'};
    core.server.handlers[putTask] = (_) => json(200, saved());
    await core.openEditor(
      task: sent.task('Mow', id: taskId, schedule: schedule, time: '08:00', policy: 'autoDiscard'),
    );
    expect(byId('section.when'), findsNothing);
    expect(
      core.words('section.policy', 'These tasks start on "stays until handled". Change it whenever you like.'),
      findsNothing,
    );
    expect(core.body(previewPlain), schedule);
    expect(find.text('In plain words.'), findsOneWidget);
    await core.type('title', 'Mow the lawn');
    await core.press('button.save');
    expect(core.body(putTask), {
      'title': 'Mow the lawn',
      'schedule': schedule,
      'time_of_day': '08:00',
      'miss_policy': 'autoDiscard',
    });
  });

  screenTest('a refusal of a schedule that is not shown stands by the Save key', size: tall, (core) async {
    core.server.handlers[putTask] = (_) => refusal(422, 'invalid_schedule');
    await core.openEditor(
      task: sent.task('Mow', id: taskId, schedule: const {'kind': 'moonPhase'}),
    );
    await core.press('button.save');
    expect(core.words('note.save', 'Server words.'), findsOneWidget);
  });

  group('delete', () {
    screenTest('asks, sends once, and returns even when the news comes before the answer', size: tall, (core) async {
      final answer = Held();
      core.server.handlers[deleteTask] = answer.call;
      final router = await core.openEditor(task: _mow, from: '/house');
      await core.press('button.delete');
      expect(core.server.count(deleteTask), 0);
      await core.pressTwice('button.delete.confirm');
      core.server.handlers[readTask] = (_) => refusal(404, 'task_not_found');
      core.socket.say('tasks.changed');
      await core.settle();
      expect(find.text("This task isn't here any more."), findsNothing);
      answer.answer(noContent());
      await core.wait(const Duration(seconds: 1));
      expect(core.server.count(deleteTask), 1);
      expect(addressOf(router), '/house');
    });

    screenTest('All tasks shows the task no more, before it is read again', size: tall, (core) async {
      Map<String, Object?> listed(String id, String title) => {
        'id': id,
        'title': title,
        'schedule': sent.oneOff,
        'next': 'any_time',
      };
      const readAll = 'GET /api/v1/tasks';
      final both = {
        'today': today,
        'running': [listed(taskId, 'Mow'), listed('5a0e5f1e-0000-4000-8000-000000000002', 'Sweep')],
        'paused': const <Object?>[],
      };
      core.server.handlers[readAll] = (_) => json(200, both);
      core.server.handlers[deleteTask] = (_) => noContent();
      final router = await core.openEditor(task: _mow, from: '/tasks');
      final read = Held();
      core.server.handlers[readAll] = read.call;
      await core.press('button.delete');
      await core.press('button.delete.confirm');
      await core.wait(const Duration(seconds: 1));
      expect(addressOf(router), '/tasks');
      expect(find.text('Sweep'), findsOneWidget);
      expect(byId('row.$taskId'), findsNothing);
      // The server has the last word.
      read.answer(json(200, both));
      await core.settle();
      expect(byId('row.$taskId'), findsOneWidget);
    });

    for (final (address, request, row, body) in [
      ('/now', readNow, 'row.o-Mow', () => sent.now(anyTime: [_mowOnNow, sent.entry('Sweep')])),
      (
        '/upcoming',
        'GET /api/v1/upcoming',
        'row.2026-12-12/$taskId',
        () => sent.upcoming({
          '2026-12-12': [
            {
              'task': {'id': taskId, 'title': 'Mow', 'schedule': sent.oneOff},
              'entry': {'task_id': taskId, 'occurrence_id': 'o-Mow', 'actionable': true, 'deadline': false},
            },
          ],
        }),
      ),
    ]) {
      screenTest('$address shows the task no more, before it is read again', size: tall, (core) async {
        core.server.handlers[request] = (_) => json(200, body());
        core.server.handlers[deleteTask] = (_) => noContent();
        final router = await core.openEditor(task: _mow, from: address);
        final read = Held();
        core.server.handlers[request] = read.call;
        await core.press('button.delete');
        await core.press('button.delete.confirm');
        await core.wait(const Duration(seconds: 1));
        expect(addressOf(router), address);
        expect(byId(row), findsNothing);
        if (address == '/now') expect(find.text('Sweep'), findsOneWidget);
        // The server has the last word.
        read.answer(json(200, body()));
        await core.settle();
        expect(byId(row), findsOneWidget);
      });
    }

    screenTest('a refusal stays in the dialog, and "not found" is done', size: tall, (core) async {
      core.server.handlers[deleteTask] = (_) => refusal(500, 'internal');
      final router = await core.openEditor(task: _mow, from: '/house');
      await core.press('button.delete');
      await core.press('button.delete.confirm');
      expect(find.text('That did not work. Try again in a moment.'), findsOneWidget);
      core.server.handlers[deleteTask] = (_) => refusal(404, 'task_not_found');
      await core.press('button.delete.confirm');
      await core.wait(const Duration(seconds: 1));
      expect(addressOf(router), '/house');
    });
  });
}
