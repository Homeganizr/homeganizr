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

void main() {
  setUpAll(loadFonts);

  for (final (size, name) in [(phone, 'phone'), (computer, 'computer')]) {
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
    expect(core.tester.getSemantics(byId('heading.page')).label, 'Mow');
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

  screenTest('what is typed is never replaced by a change from elsewhere', size: tall, (core) async {
    core.server.handlers[putTask] = (_) => json(200, saved());
    await core.openEditor(task: _mow);
    await core.type('title', 'Mow the lawn');
    core.server.handlers[readTask] = (_) => json(200, {..._mow, 'title': 'Elsewhere', 'notes': 'Theirs'});
    core.socket.say('tasks.changed');
    await core.wait();
    expect(core.server.count(readTask), 2);
    expect(core.tester.getSemantics(byId('heading.page')).label, 'Elsewhere');
    expect((core.typed('title'), core.typed('notes')), ('Mow the lawn', 'Front'));
    await core.press('button.save');
    expect((core.body(putTask)['title'], core.body(putTask)['notes']), ('Mow the lawn', 'Front'));
  });

  group('the place', () {
    screenTest('follows the task until the member chooses one', size: tall, (core) async {
      core.server.handlers[putTask] = (_) => json(200, saved());
      await core.openEditor(task: _mow);
      core.server.handlers[readTask] = (_) => json(200, {..._mow, 'place_id': 'garage'});
      core.socket.say('tasks.changed');
      await core.wait();
      expect(core.words('select.place', 'Garage'), findsOneWidget);
      await core.press('select.place');
      await core.press('select.place.sink');
      core.server.handlers[readTask] = (_) => json(200, _mow);
      core.socket.say('tasks.changed');
      await core.wait();
      expect(core.words('select.place', 'Kitchen › Under the sink'), findsOneWidget);
      await core.press('button.save');
      expect(core.body(putTask)['place_id'], 'sink');
    });

    screenTest('No place is said to the server', size: tall, (core) async {
      core.server.handlers[putTask] = (_) => json(200, saved());
      await core.openEditor(task: _mow);
      await core.press('select.place');
      await core.press('select.place.');
      await core.press('button.save');
      expect(core.body(putTask)['no_place'], isTrue);
    });
  });

  screenTest('a person who has left is Nobody, and that is saved', size: tall, (core) async {
    core.server.handlers[putTask] = (_) => json(200, saved());
    await core.openEditor(task: _mow);
    core.server.handlers[readMembers] = (_) => json(200, [members.first]);
    core.socket.say('members.changed');
    await core.wait();
    expect(core.chosen('choice.person.'), isTrue);
    await core.press('button.save');
    expect(core.body(putTask).containsKey('assignee_id'), isFalse);
  });

  group('a task that is not here', () {
    screenTest('leads to Now, with the filter only', size: tall, (core) async {
      core.server.handlers[readTask] = (_) => refusal(404, 'task_not_found');
      final router = await core.openEditor(id: taskId, from: '/tasks?who=sam&q=mow');
      expect(find.text("This task isn't here any more."), findsOneWidget);
      expect(byId('button.save'), findsNothing);
      await core.press('link.now');
      expect(addressOf(router), '/now?who=sam');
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
    expect(find.text('The task could not be loaded.'), findsOneWidget);
    final (tasks, lists) = (core.server.count(readTask), core.server.count(readPlaces));
    final answer = Held();
    core.server.handlers[readTask] = answer.call;
    await core.pressTwice('button.editor.retry');
    expect((core.server.count(readTask), core.server.count(readPlaces)), (tasks + 1, lists));
    answer.answer(json(200, _mow));
    await core.wait();
    expect(core.typed('title'), 'Mow');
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
      await core.wait();
      expect(core.chosen('toggle.paused'), isTrue, reason: 'before the next read has landed');
      read.answer(json(200, {..._mow, 'paused': true}));
      await core.wait();
      expect(core.chosen('toggle.paused'), isTrue);
      expect(core.typed('title'), 'Typed');
      expect(core.server.count(putTask), 0);
    });

    screenTest('a refusal puts the switch back and says why', size: tall, (core) async {
      core.server.handlers[pause] = (_) => refusal(409, 'other');
      await core.openEditor(task: _mow);
      await core.press('toggle.paused');
      expect(core.chosen('toggle.paused'), isFalse);
      expect(core.words('note.paused', 'Server words.'), findsOneWidget);
    });

    screenTest('a pause from elsewhere shows', size: tall, (core) async {
      await core.openEditor(task: _mow);
      core.server.handlers[readTask] = (_) => json(200, {..._mow, 'paused': true});
      core.socket.say('tasks.changed');
      await core.wait();
      expect(core.chosen('toggle.paused'), isTrue);
    });

    screenTest('a one-off task has none', size: tall, (core) async {
      await core.openEditor(task: sent.task('Mow', id: taskId));
      expect(byId('toggle.paused'), findsNothing);
      expect(byId('button.delete'), findsOneWidget);
    });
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
      await core.wait();
      expect(find.text("This task isn't here any more."), findsNothing);
      answer.answer(noContent());
      await core.wait(const Duration(seconds: 1));
      expect(core.server.count(deleteTask), 1);
      expect(addressOf(router), '/house');
    });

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
