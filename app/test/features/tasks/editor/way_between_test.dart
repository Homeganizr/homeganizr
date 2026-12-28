import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support.dart';
import '../entries.dart' as sent;
import 'editor.dart';

const _line = 'Saved. It will show on Now on Saturday 12 December 2026.';

const _onUpcoming = 'link.task.2026-12-12/$taskId';

/// A household with one task, Mow, on Now, in Upcoming and in All tasks. It is gone from them once it is deleted.
Future<GoRouter> _open(Core core, String address) async {
  var isThere = true;
  final now = {...sent.entry('Mow'), 'task_id': taskId};
  final listed = {
    'id': taskId,
    'title': 'Mow',
    'schedule': sent.oneOff,
    'next': 'any_time',
    'places': <Object?>[],
    'steps': const <Object?>[],
  };
  final onDay = {
    'task': {'id': taskId, 'title': 'Mow', 'schedule': sent.oneOff, 'places': <Object?>[], 'steps': const <Object?>[]},
    'entry': {'task_id': taskId, 'occurrence_id': 'o-Mow', 'actionable': true, 'deadline': false},
  };
  core.server.handlers.addAll({
    'GET /api/v1/upcoming': (_) => json(
      200,
      sent.upcoming({
        if (isThere) '2026-12-12': [onDay],
      }),
    ),
    readNow: (_) => json(200, sent.now(anyTime: [if (isThere) now])),
    'GET /api/v1/tasks': (_) => json(200, {
      'today': today,
      'running': [if (isThere) listed],
      'paused': <Object?>[],
    }),
    readMembers: (_) => json(200, members),
    readPlaces: (_) => json(200, places),
    readTask: (_) => isThere ? json(200, sent.task('Mow', id: taskId)) : refusal(404, 'task_not_found'),
    previewPlain: (_) => json(200, sent.preview('In plain words.')),
    postTask: (_) => json(201, saved()),
    putTask: (_) => json(200, saved()),
    deleteTask: (_) {
      isThere = false;
      return noContent();
    },
  });
  final router = await openApp(core, address, me: member());
  await core.settle();
  return router;
}

void main() {
  setUpAll(loadFonts);

  for (final (address, link) in [
    ('/now', 'link.task.o-Mow'),
    ('/now?who=none', 'link.task.o-Mow'),
    ('/upcoming?who=none', _onUpcoming),
    ('/tasks?q=mow&sort=az&who=none', 'link.task.$taskId'),
  ]) {
    group('from $address', () {
      Future<GoRouter> edit(Core core) async {
        final router = await _open(core, address);
        await core.press(link);
        expect(addressOf(router), '/tasks/$taskId');
        expect(core.typed('title'), 'Mow');
        return router;
      }

      screenTest('a saved task returns there', size: tall, (core) async {
        final router = await edit(core);
        await core.type('title', 'Mow the lawn');
        await core.press('button.save');
        expect(core.server.count(putTask), 1);
        expect(addressOf(router), address);
        expect(byId(link), findsOneWidget);
      });

      screenTest('Cancel returns there and sends nothing', size: tall, (core) async {
        final router = await edit(core);
        await core.type('title', 'Mow the lawn');
        await core.press('link.cancel');
        expect(addressOf(router), address);
        expect(core.server.count(putTask), 0);
      });

      screenTest('a deleted task returns there, and is off the list', size: tall, (core) async {
        final router = await edit(core);
        await core.press('button.delete');
        await core.press('button.delete.confirm');
        await core.wait(const Duration(seconds: 1));
        await core.settle();
        expect(addressOf(router), address);
        expect(byId(link), findsNothing);
      });

      screenTest('"Add task" returns there, saved or cancelled', size: tall, (core) async {
        final router = await _open(core, address);
        for (final key in ['button.save', 'link.cancel']) {
          await core.press('link.add-task');
          expect(addressOf(router), '/tasks/new');
          await core.type('title', 'Sweep');
          await core.press(key);
          expect(addressOf(router), address);
        }
        expect(core.server.count(postTask), 1);
      });
    });
  }

  screenTest('a task saved for a later day is told on Now, once', size: tall, (core) async {
    final router = await _open(core, '/now?who=none');
    core.server.handlers[postTask] = (_) => json(201, saved(showsFrom: '2026-12-12'));
    await core.press('link.add-task');
    await core.type('title', 'Sweep');
    await core.press('button.save');
    expect(addressOf(router), '/now?who=none');
    expect(find.text(_line), findsOneWidget);
    await core.press('link.add-task');
    await core.press('link.cancel');
    expect(addressOf(router), '/now?who=none');
    expect(find.text(_line), findsNothing);
  });

  for (final (address, link) in [('/upcoming?who=none', _onUpcoming), ('/tasks?sort=az', 'link.task.$taskId')]) {
    screenTest('saved for a later day from $address it returns there, and Now says nothing', size: tall, (core) async {
      final router = await _open(core, address);
      core.server.handlers[putTask] = (_) => json(200, saved(showsFrom: '2026-12-12'));
      core.server.handlers[postTask] = (_) => json(201, saved(showsFrom: '2026-12-12'));
      await core.press(link);
      await core.press('button.save');
      expect(core.server.count(putTask), 1);
      expect(addressOf(router), address);
      expect(byId(link), findsOneWidget);
      await core.press('link.add-task');
      await core.type('title', 'Sweep');
      await core.press('button.save');
      expect(core.server.count(postTask), 1);
      expect(addressOf(router), address);
      router.go('/now');
      await core.settle();
      expect(byId('link.task.o-Mow'), findsOneWidget);
      expect(find.text(_line), findsNothing);
    });
  }

  screenTest('from a place in Things: to Now, "Add task", a place from the choice, and back to Now', size: tall, (
    core,
  ) async {
    final router = await _open(core, '/things');
    expect(core.heading, 'Things');
    router.go('/things/garage');
    await core.settle();
    expect(core.heading, 'Garage');
    // The page of a place has no "Add task": it is in the head of the screens of tasks, on a phone too.
    core.tester.view.physicalSize = tallPhone;
    await core.settle();
    await core.press('link.nav.now');
    await core.press('link.add-task');
    expect(addressOf(router), '/tasks/new');
    await core.type('title', 'Sweep');
    await core.press('button.places.choose');
    await core.wait(const Duration(seconds: 1));
    await core.press('button.picker.place.garage');
    await core.press('button.picker.confirm');
    await core.wait(const Duration(seconds: 1));
    expect(core.words('row.task-place.garage', 'Garage'), findsOneWidget);
    await core.press('button.save');
    expect(core.body(postTask)['place_ids'], ['garage']);
    expect(addressOf(router), '/now');
  });

  screenTest('from an item: every way out of the editor leads back to it', size: tall, (core) async {
    final router = await _open(core, '/things');
    const item = '/things/items/drill';
    core.server.handlers['GET /api/v1/items/drill'] = (_) => json(200, {
      'id': 'drill',
      'place_id': 'garage',
      'name': 'Drill',
      'tasks': [
        {'id': taskId, 'title': 'Mow', 'paused': false, 'next': 'any_time'},
      ],
      'more_tasks': false,
    });
    // Saved for a later day too: the item shows the task, with its next date.
    core.server.handlers[putTask] = (_) => json(200, saved(showsFrom: '2026-12-12'));
    router.go(item);
    await core.settle();
    for (final key in ['link.back', 'link.cancel', 'button.save']) {
      await core.press('link.task.$taskId');
      expect(addressOf(router), '/tasks/$taskId');
      await core.press(key);
      expect(addressOf(router), item);
    }
    expect(core.server.count(putTask), 1);
  });

  screenTest('from a place: every way out of the editor leads back to it', size: tall, (core) async {
    final router = await _open(core, '/things');
    core.server.handlers['GET /api/v1/tasks'] = (_) => json(200, {
      'today': today,
      'running': [
        {
          'id': taskId,
          'title': 'Mow',
          'schedule': sent.oneOff,
          'next': 'any_time',
          'steps': const <Object?>[],
          'places': [sent.place('Garage', id: 'garage')],
        },
      ],
      'paused': const <Object?>[],
    });
    core.server.handlers[putTask] = (_) => json(200, saved(showsFrom: '2026-12-12'));
    router.go('/things/garage');
    await core.settle();
    for (final key in ['link.back', 'link.cancel', 'button.save']) {
      await core.press('link.task.$taskId');
      expect(addressOf(router), '/tasks/$taskId');
      await core.press(key);
      expect(addressOf(router), '/things/garage');
    }
    expect(core.server.count(putTask), 1);
  });
}
