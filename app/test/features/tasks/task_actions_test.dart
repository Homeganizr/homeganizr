import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/tasks/now_query.dart';
import 'package:homeganizr/features/tasks/task_actions.dart';
import 'package:homeganizr/features/tasks/task_row.dart';
import 'package:homeganizr/features/tasks/undo_window.dart';
import 'package:homeganizr/features/tasks/upcoming_query.dart';

import '../../core/support.dart';
import 'entries.dart' as sent;

/// How the server answers a completion.
enum Done { ok, taken, limited }

/// How it answers an undo.
enum Undone { ok, late, busy }

/// What can happen in any order: the completion is written, and answered; Undo is pressed, and answered; a live message
/// starts a read, and that read lands with what the server held when it started.
enum Step { written, answered, undo, undoAnswered, live, read }

const _any = 'anyTime';

/// Now holds X, A and B in "Any time". The member acts on A.
class _World {
  _World(this.core, {this.done = Done.ok, this.undone = Undone.ok, this.next}) {
    core.server.handlers
      ..['GET /api/v1/now'] = (request) {
        final body = json(200, now());
        if (!holdNextRead) return body;
        holdNextRead = false;
        final answer = heldRead.call(request);
        _landing = body;
        return answer;
      }
      ..['POST /api/v1/occurrences/o-A/complete'] = heldDone.call
      ..['POST /api/v1/occurrences/o-A/discard'] = heldDone.call
      ..['POST /api/v1/occurrences/o-A/undo'] = heldUndo.call;
  }

  final Core core;
  final Done done;
  final Undone undone;
  final String? next;
  bool open = true;
  bool holdNextRead = false;
  final heldDone = Held();
  final heldUndo = Held();
  final heldRead = Held();
  ResponseBody? _landing;

  Map<String, Object?> now() => sent.now(anyTime: [sent.entry('X'), if (open) sent.entry('A'), sent.entry('B')]);

  void write() {
    if (done != Done.limited) open = false;
  }

  void answerDone() => heldDone.answer(switch (done) {
    Done.ok => json(200, {'next_date': ?next, if (next != null) 'next_occurrence_id': 'o-A2'}),
    Done.taken => refusal(409, 'occurrence_not_open'),
    Done.limited => refusal(429, 'too_many_requests'),
  });

  void answerUndo() {
    if (undone == Undone.ok) open = true;
    heldUndo.answer(switch (undone) {
      Undone.ok => noContent(),
      Undone.late => refusal(409, 'cannot_undo'),
      Undone.busy => refusal(503, 'unavailable'),
    });
  }

  void landRead() => heldRead.answer(_landing!);

  TaskActions get actions => core.container.read(taskActionsProvider.notifier);
  AskedTasks get asked => core.container.read(taskActionsProvider);
  RowGroups get lists => asked.overNow(core.container.read(nowTasksProvider))!;
  String get rows => lists.groups[_any]!.map((row) => row.title).join(' ');
  TaskRow get a => RowGroups.ofNow(core.container.read(nowTasksProvider).data!).groups[_any]![1];

  Future<void> start() async {
    await core.open(me: member());
    core.socket.hello();
    core.show(nowTasksProvider);
    await core.wait();
  }
}

List<List<Step>> _orders(Done done) {
  List<List<T>> permutations<T>(List<T> items) => items.length <= 1
      ? [items]
      : [
          for (final item in items)
            for (final rest in permutations([...items]..remove(item))) [item, ...rest],
        ];
  final seen = <String, List<Step>>{};
  for (final steps in permutations(Step.values)) {
    int at(Step step) => steps.indexOf(step);
    if (at(Step.written) > at(Step.answered) ||
        at(Step.undo) > at(Step.undoAnswered) ||
        at(Step.live) > at(Step.read)) {
      continue;
    }
    // A refusal that came first took the row's Undo away.
    final refusedFirst = done != Done.ok && at(Step.undo) > at(Step.answered);
    final kept = [
      for (final step in steps)
        if (!(step == Step.written && done == Done.limited) &&
            !(refusedFirst && (step == Step.undo || step == Step.undoAnswered)))
          step,
    ];
    seen['$kept'] = kept;
  }
  return seen.values.toList();
}

void main() {
  for (final done in Done.values) {
    for (final undone in Undone.values) {
      coreTest('completion ${done.name}, undo ${undone.name}: every order shows the row when it is open, and ends on '
          'what the server holds', (outer) async {
        for (final steps in _orders(done)) {
          final core = Core(outer.tester);
          final world = _World(core, done: done, undone: undone);
          await world.start();
          final row = world.a;
          final order = ['o-X', 'o-A', 'o-B'];
          var (answered, pressed, undoAnswered) = (false, false, false);
          void check(Object step) {
            final open = answered && done != Done.ok
                ? done == Done.limited
                : pressed && (!undoAnswered || !answered || undone == Undone.ok);
            expect(world.rows, open ? 'X A B' : 'X B', reason: '$steps, after $step');
          }

          world.actions.act(TaskAction.complete, row, surface: TaskSurface.now, group: _any, order: order).ignore();
          await core.wait();
          check('the press');
          var undoDue = false;
          for (final step in steps) {
            switch (step) {
              case Step.written:
                world.write();
              case Step.answered:
                world.answerDone();
                answered = true;
              case Step.undo:
                pressed = true;
                world.actions.undo(row, surface: TaskSurface.now, group: _any, order: order).ignore();
              case Step.undoAnswered:
                undoDue = true;
              case Step.live:
                world.holdNextRead = true;
                core.socket.say('tasks.changed');
              case Step.read:
                // Given up when a write was answered meanwhile. Then it changes nothing.
                world.landRead();
            }
            await core.wait();
            if (undoDue && world.heldUndo.waiting > 0) {
              world.answerUndo();
              undoAnswered = true;
              await core.wait();
            }
            check(step);
          }
          expect(world.asked.isBusy('o-A'), isFalse, reason: '$steps');
          expect(world.rows, world.open ? 'X A B' : 'X B', reason: '$steps, at the end');
          core.container.dispose();
        }
      });
    }
  }

  coreTest('one press, one request: a second press does nothing while the first is on its way', (core) async {
    final world = _World(core);
    await world.start();
    final row = world.a;
    for (final action in [TaskAction.complete, TaskAction.complete, TaskAction.discard]) {
      world.actions.act(action, row, surface: TaskSurface.now, group: _any, order: const []).ignore();
    }
    await core.wait();
    expect(world.heldDone.waiting, 1);
    expect(world.asked.isBusy('o-A'), isTrue);
  });

  coreTest('a read that failed does not bring a done row back', (core) async {
    final world = _World(core);
    await world.start();
    world.actions.act(TaskAction.complete, world.a, surface: TaskSurface.now, group: _any, order: const []).ignore();
    await core.wait();
    core.server.handlers['GET /api/v1/now'] = (_) => refusal(503, 'unavailable');
    world.answerDone();
    await core.wait();
    await core.wait(const Duration(seconds: 10));
    expect(core.container.read(nowTasksProvider).failure, isNotNull);
    expect(world.rows, 'X B');
  });

  coreTest('a new session starts empty, and an undo that waited is never sent in it', (core) async {
    final world = _World(core);
    await world.start();
    final row = world.a;
    final refused = <String>[];
    world.actions.onRefused((id, _, _) => refused.add(id));
    world.actions.act(TaskAction.complete, row, surface: TaskSurface.now, group: _any, order: const []).ignore();
    world.actions.undo(row, surface: TaskSurface.now, group: _any, order: const []).ignore();
    await core.wait();
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'ana'));
    core.session.refresh().ignore();
    await core.wait();
    expect(core.state.me!.member.id, 'ana');
    expect(world.asked.isBusy('o-A'), isFalse);
    world.answerDone();
    await core.wait();
    expect(world.heldUndo.waiting, 0);
    expect(refused, isEmpty);
    expect(world.rows, 'X A B');
  });

  group('Now and Upcoming together', () {
    coreTest('done on Upcoming: a copy of Now from before never shows it, also when its own read fails', (core) async {
      final world = _World(core);
      core.server.handlers['GET /api/v1/upcoming'] = (_) => json(
        200,
        sent.upcoming({
          '2026-12-11': [if (world.open) sent.upcomingEntry('A')],
          '2026-12-12': [sent.upcomingEntry('Y')],
        }),
      );
      await core.open(me: member());
      core.socket.hello();
      final nowScreen = core.show(nowTasksProvider);
      await core.wait();
      nowScreen.close();
      core.show(upcomingTasksProvider);
      core.show(undoWindowProvider(TaskSurface.upcoming));
      await core.wait();
      final upcoming = world.asked.overUpcoming(core.container.read(upcomingTasksProvider))!;
      final row = upcoming.groups['2026-12-11']!.single;
      core.container.read(undoWindowProvider(TaskSurface.upcoming).notifier).done(row, '2026-12-11');
      expect(world.rows, 'X B', reason: 'the copy of Now still has it');
      await core.wait();
      world.write();
      world.answerDone();
      await core.wait(const Duration(seconds: 7));
      expect(world.asked.overUpcoming(core.container.read(upcomingTasksProvider))!.groups.keys, [
        '2026-12-12',
      ], reason: 'the undo time is over and the date is empty');
      core.server.handlers['GET /api/v1/now'] = (_) => refusal(503, 'unavailable');
      core.show(nowTasksProvider);
      await core.wait(const Duration(seconds: 10));
      expect(world.rows, 'X B');
    });

    coreTest('a calendar task done early: the following date gets the check, and Undo turns it back', (core) async {
      final weekly = sent.calendar({'pattern': 'interval', 'every': 1, 'unit': 'weeks'});
      final world = _World(core, next: '2026-12-10');
      var stage = 0;
      core.server.handlers['GET /api/v1/upcoming'] = (_) => json(
        200,
        sent.upcoming({
          if (stage != 1) '2026-12-03': [sent.upcomingEntry('A', schedule: weekly)],
          '2026-12-10': [
            sent.upcomingEntry('Y'),
            if (stage == 1)
              sent.upcomingEntry('A', schedule: weekly, occurrence: 'o-A2')
            else
              sent.upcomingEntry('A', schedule: weekly, plain: true),
          ],
        }),
      );
      await core.open(me: member());
      core.socket.hello();
      core.show(upcomingTasksProvider);
      final window = undoWindowProvider(TaskSurface.upcoming);
      core.show(window);
      await core.wait();
      RowGroups lists() => world.asked.overUpcoming(core.container.read(upcomingTasksProvider))!;
      List<String> shown() => [
        for (final MapEntry(key: date, value: items) in core.container.read(window).over(lists()).entries)
          for (final item in items)
            '${date.substring(8)} ${item.row.title}${item.row.occurrenceId == null
                ? ' plain'
                : item.waiting != null
                ? ' waits'
                : ''}',
      ];
      expect(shown(), ['03 A', '10 Y', '10 A plain']);
      core.container.read(window.notifier).done(lists().groups['2026-12-03']!.single, '2026-12-03');
      await core.wait();
      stage = 1;
      world.answerDone();
      await core.wait();
      expect(shown(), ['03 A waits', '10 Y', '10 A']);
      core.container.read(window.notifier).undo('o-A');
      await core.wait();
      expect(shown(), ['03 A', '10 Y', '10 A plain']);
      stage = 2;
      world.answerUndo();
      await core.wait();
      expect(shown(), ['03 A', '10 Y', '10 A plain']);
    });

    coreTest('a read that lands before the answer to the undone action shows one row that can be acted on', (
      core,
    ) async {
      final world = _World(core, next: '2026-12-10');
      await world.start();
      final row = world.a;
      final order = ['o-X', 'o-A', 'o-B'];
      world.actions.act(TaskAction.complete, row, surface: TaskSurface.now, group: _any, order: order).ignore();
      await core.wait();
      world.actions.undo(row, surface: TaskSurface.now, group: _any, order: order).ignore();
      // The server has carried the action out, and its answer has not come.
      core.server.handlers['GET /api/v1/now'] = (_) => json(
        200,
        sent.now(
          anyTime: [
            sent.entry('X'),
            {...sent.entry('A'), 'occurrence_id': 'o-A2'},
          ],
        ),
      );
      core.socket.say('tasks.changed');
      await core.wait();
      expect(world.rows, 'X A');
      expect(world.lists.groups[_any]!.last.occurrenceId, 'o-A');
    });

    coreTest('a replacement made elsewhere on the date of the next occurrence shows after an undo', (core) async {
      final world = _World(core, next: '2026-12-10');
      await world.start();
      final row = world.a;
      final order = ['o-X', 'o-A', 'o-B'];
      world.actions.act(TaskAction.complete, row, surface: TaskSurface.now, group: _any, order: order).ignore();
      await core.wait();
      core.server.handlers['GET /api/v1/now'] = (_) => json(
        200,
        sent.now(
          anyTime: [
            sent.entry('X'),
            {...sent.entry('A', date: '2026-12-10'), 'occurrence_id': 'o-new'},
          ],
        ),
      );
      world.answerDone();
      await core.wait();
      world.actions.undo(row, surface: TaskSurface.now, group: _any, order: order).ignore();
      await core.wait();
      expect(world.rows, 'X A');
      expect(world.lists.groups[_any]!.last.occurrenceId, 'o-new');
    });

    coreTest('an undone task that was replaced elsewhere shows once', (core) async {
      final world = _World(core);
      await world.start();
      final row = world.a;
      world.actions
          .act(TaskAction.complete, row, surface: TaskSurface.now, group: _any, order: ['o-X', 'o-A', 'o-B'])
          .ignore();
      await core.wait();
      core.server.handlers['GET /api/v1/now'] = (_) => json(
        200,
        sent.now(
          anyTime: [
            sent.entry('X'),
            {...sent.entry('A'), 'occurrence_id': 'o-new'},
          ],
        ),
      );
      world.answerDone();
      await core.wait();
      world.actions.undo(row, surface: TaskSurface.now, group: _any, order: ['o-X', 'o-A', 'o-B']).ignore();
      await core.wait();
      expect(world.rows, 'X A');
      expect(world.lists.groups[_any]!.last.occurrenceId, 'o-new');
    });
  });

  test('a row laid back goes after the nearest one that stood before it, else before the nearest one after it', () {
    List<String> lay(List<String> list, List<String> keys, List<String> order) =>
        laidIn(list, (key) => key, [for (final key in keys) (key: key, item: key, order: order)]);
    expect(lay(['x', 'b'], ['a'], ['x', 'a', 'b']), ['x', 'a', 'b']);
    expect(lay(['b', 'c'], ['a'], ['x', 'a', 'b']), ['a', 'b', 'c']);
    expect(lay(['n', 'm'], ['a'], ['x', 'a']), ['n', 'm', 'a']);
    expect(lay(['c'], ['b', 'a'], ['a', 'b', 'c']), ['a', 'b', 'c']);
    expect(lay(['c', 'a'], ['a'], ['a', 'c']), ['a', 'c']);
  });
}
