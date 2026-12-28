import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/shell/shell.dart';

import '../browser.dart';
import '../support.dart';
import 'entries.dart' show afterCompletion, calendar, oneOff;
import 'household.dart';

const _tasks = 'GET /api/v1/tasks';

Map<String, Object?> _task(
  String id,
  String title, {
  Object? schedule = oneOff,
  String? next = 'any_time',
  String? date,
  String? time,
  Map<String, Object?>? assignee,
  Map<String, Object?>? inRoom,
  List<Object?> steps = const [],
}) => {
  'id': id,
  'title': title,
  'schedule': schedule,
  'next': ?next,
  'next_date': ?date,
  'time_of_day': ?time,
  if (assignee != null) 'assignee': {...assignee}..remove('owner'),
  'steps': steps,
  'places': [
    if (inRoom != null) {'id': inRoom['id'], 'name': inRoom['name'], 'room_id': inRoom['id']},
  ],
};

Map<String, Object?> _lists(List<Object?> running, [List<Object?> paused = const []]) => {
  'today': '2026-12-02',
  'running': running,
  'paused': paused,
};

final _sample = _lists(
  [
    _task(
      'fig',
      'Water the fiddle-leaf',
      schedule: afterCompletion(1, 'weeks'),
      next: 'today',
      time: '08:00',
      assignee: person(sam, 'Sam'),
    ),
    _task('filter', 'Change AC filter', next: 'on_list_now', inRoom: room(garage, 'Garage')),
    _task(
      'vacuum',
      'Vacuum the stairs',
      schedule: calendar({'pattern': 'interval', 'every': 2, 'unit': 'weeks'}),
      next: 'date',
      date: '2026-12-03',
      time: '12:30',
    ),
    _task('bins', 'Put the bins out', next: 'date', date: '2026-12-08', assignee: person(alex, 'Alex')),
    _task(
      'boiler',
      'Book the boiler service',
      schedule: {
        'kind': 'oneOff',
        'when': {'mode': 'deadline', 'date': '2026-12-11'},
      },
      next: 'deadline',
      date: '2026-12-11',
    ),
    _task('passports', 'Renew the passports', next: 'date', date: '2027-01-05'),
    _task('evier', 'Déboucher l’évier'),
  ],
  [
    _task('pool', 'Clean the pool', next: null, assignee: person(sam, 'Sam')),
    _task('hedge', 'Cut the hedge', next: null),
  ],
);

void main() {
  setUpAll(loadFonts);

  /// The titles in a section, from the top.
  String titles(WidgetTester tester, String section) => byId('section.$section').evaluate().isEmpty
      ? ''
      : linksIn(tester, byId('section.$section')).where((label) => !label.startsWith('Edit ')).join(', ');
  Finder textIn(String row, String text) => find.descendant(of: byId('row.$row'), matching: find.text(text));
  final field = find.byType(EditableText);
  bool focused(WidgetTester tester) => tester.widget<EditableText>(field).focusNode.hasFocus;

  for (final size in const [Size(375, 1400), Size(1280, 1000)]) {
    screenTest(
      'a running task says how many of its steps are ticked, a paused one nothing, at ${size.width.toInt()}px',
      size: size,
      (core) async {
        const hoover = {'id': 's1', 'text': 'Hoover', 'ticked': true};
        const mop = {'id': 's2', 'text': 'Mop', 'ticked': false};
        core.server.handlers[_tasks] = (_) => json(
          200,
          _lists(
            [
              _task('clean', 'Clean', steps: [hoover, mop]),
              _task('bins', 'Bins'),
            ],
            [
              _task('pool', 'Pool', next: null, steps: [mop]),
            ],
          ),
        );
        await openApp(core, '/tasks', me: household(core));
        expect(textIn('clean', '1/2'), findsOneWidget);
        expect(find.textContaining(RegExp(r'^\d+/\d+$')), findsOneWidget);
      },
    );
  }

  for (final (name, size) in [('phone', const Size(375, 2400)), ('computer', const Size(1280, 1400))]) {
    screenTest('it shows both lists in the server\'s order, on the $name', size: size, (core) async {
      core.server.handlers[_tasks] = (_) => json(200, _sample);
      await openApp(core, '/tasks', me: household(core));
      expect(
        titles(core.tester, 'running'),
        'Water the fiddle-leaf, Change AC filter, Vacuum the stairs, Put the bins out, Book the boiler service, '
        'Renew the passports, Déboucher l’évier',
      );
      expect(titles(core.tester, 'paused'), 'Clean the pool, Cut the hedge');
      for (final (row, words) in [
        ('fig', ['Every week after it\'s done', 'Today', '8:00 AM', 'Sam', 'Edit']),
        ('filter', ['One-off', 'On the list now', 'Garage']),
        ('vacuum', ['Tomorrow', '12:30 PM']),
        ('bins', ['Tue 8 Dec', 'Alex']),
        ('boiler', ['Deadline · one-off', 'By Fri 11 Dec']),
        ('passports', ['Tue 5 Jan 2027']),
        ('evier', ['Any time']),
        ('pool', ['PAUSED', 'Sam']),
      ]) {
        for (final text in words) {
          expect(textIn(row, text), findsOneWidget, reason: '$row: $text');
        }
      }
      final sorted = core.tester.getTopRight(byId('choice.sort.az')).dx;
      expect(core.tester.getTopRight(byId('section.running')).dx - sorted, inInclusiveRange(0, 8));
      expect(byId('choice.who.$alex'), findsOneWidget);
      expect(core.tester.getSemantics(byId('link.edit.pool')).label, 'Edit Clean the pool');
      expect(find.textContaining(RegExp('late|overdue|missed|since', caseSensitive: false)), findsNothing);
      for (final part in ['section.running', 'section.paused', 'filters']) {
        expectWordsApart(core.tester, within: byId(part));
      }
    });
  }

  screenTest('Find looks in both lists, whatever the case and the accents, and leaves no trail', (core) async {
    final browser = FakeBrowser(core);
    core.server.handlers[_tasks] = (_) => json(200, _sample);
    final router = await openApp(core, '/tasks', me: household(core));
    await core.tester.enterText(field, 'THE');
    await core.tester.enterText(field, 'the h');
    await core.wait();
    expect((titles(core.tester, 'running'), titles(core.tester, 'paused')), ('', 'Cut the hedge'));
    await core.tester.enterText(field, 'EVIER');
    await core.wait();
    expect((titles(core.tester, 'running'), titles(core.tester, 'paused')), ('Déboucher l’évier', ''));
    expect((addressOf(router), browser.addresses.length), ('/tasks?q=EVIER', 1));
    expect(focused(core.tester), isTrue);
    await core.tester.enterText(field, '');
    await core.wait();
    expect(addressOf(router), '/tasks');
  });

  screenTest('A to Z sorts the running tasks, in the address', (core) async {
    final browser = FakeBrowser(core);
    core.server.handlers[_tasks] = (_) => json(200, _sample);
    final router = await openApp(core, '/tasks?sort=size', me: household(core));
    expect(titles(core.tester, 'running'), startsWith('Water the fiddle-leaf'));
    await core.tester.tap(byId('choice.sort.az'));
    await core.wait();
    expect((addressOf(router), browser.addresses.length), ('/tasks?sort=az', 1));
    expect(titles(core.tester, 'running'), startsWith('Book the boiler service, Change AC filter, Déboucher'));
    expect(titles(core.tester, 'paused'), 'Clean the pool, Cut the hedge');
    await core.tester.tap(byId('choice.sort.next'));
    await core.wait();
    expect(addressOf(router), '/tasks');
  });

  screenTest('Find, Sort and the filter work together, and Back brings the field back', (core) async {
    final browser = FakeBrowser(core);
    core.server.handlers[_tasks] = (_) => json(200, _sample);
    final router = await openApp(core, '/tasks?q=the&sort=az', me: household(core));
    expect(core.tester.widget<EditableText>(field).controller.text, 'the');
    await core.tester.tap(byId('choice.who.me'));
    await core.wait();
    expect(
      (titles(core.tester, 'running'), titles(core.tester, 'paused')),
      ('Water the fiddle-leaf', 'Clean the pool'),
    );
    await core.tester.enterText(field, 'pool');
    await core.wait();
    await browser.back();
    expect(addressOf(router), '/tasks?q=the&sort=az');
    expect(core.tester.widget<EditableText>(field).controller.text, 'the');
  });

  screenTest('nothing matches: "Show every task" clears all but the order', (core) async {
    final browser = FakeBrowser(core);
    core.server.handlers[_tasks] = (_) => json(200, _sample);
    final router = await openApp(core, '/tasks?q=zebra&sort=az&who=me&room=$kitchen', me: household(core));
    expect(find.text('No tasks match'), findsOneWidget);
    core.tester.takeAnnouncements();
    await core.tester.tap(byId('button.tasks.show-all'));
    await core.wait();
    expect((addressOf(router), browser.addresses.length), ('/tasks?sort=az', 2));
    expect(core.tester.widget<EditableText>(field).controller.text, '');
    expect(titles(core.tester, 'paused'), 'Clean the pool, Cut the hedge');
    expect(core.tester.takeAnnouncements().map((said) => said.message), ['Filters cleared. Showing everything.']);
    await core.tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await core.wait();
    expect(addressOf(router), '/tasks?sort=az&who=me');
  });

  screenTest('a title and an Edit key open the task, which returns to the same list', (core) async {
    core.server.handlers[_tasks] = (_) => json(200, _sample);
    final router = await openApp(core, '/tasks?q=the', me: household(core));
    for (final link in ['link.task.bins', 'link.edit.bins']) {
      await core.tester.ensureVisible(byId(link));
      await core.tester.tap(byId(link));
      await core.wait();
      expect(addressOf(router), '/tasks/bins');
      final origin = EditorOrigin.of(core.container.read(routerProvider).state);
      expect((origin.from, origin.tasks), ('/tasks?q=the', true));
      router.go(origin.from);
      await core.wait();
    }
  });

  screenTest('no task at all: a way to add one, and no Find', (core) async {
    core.server.handlers[_tasks] = (_) => json(200, _lists([]));
    final router = await openApp(core, '/tasks', me: household(core));
    expect(find.text('No tasks yet'), findsOneWidget);
    expect(field, findsNothing);
    expect(byId('choice.who'), findsOneWidget);
    await core.tester.tap(byId('link.tasks.add'));
    await core.wait();
    expect(addressOf(router), '/tasks/new');
  });

  screenTest('it follows the live events, and keeps what is typed and the order', (core) async {
    core.server.handlers[_tasks] = (_) => json(200, _sample);
    final router = await openApp(core, '/tasks?sort=az', me: household(core));
    await core.tester.enterText(field, 'bins');
    await core.wait();
    core.server.handlers[_tasks] = (_) => json(200, _lists([], [_task('bins', 'Put the bins out', next: null)]));
    for (final event in ['tasks.changed', 'places.changed', 'members.changed']) {
      final before = core.server.count(_tasks);
      core.socket.say(event);
      await core.wait(const Duration(seconds: 1));
      expect(core.server.count(_tasks), greaterThan(before), reason: event);
    }
    expect((titles(core.tester, 'running'), titles(core.tester, 'paused')), ('', 'Put the bins out'));
    expect(addressOf(router), '/tasks?sort=az&q=bins');
    expect(focused(core.tester), isTrue);
  });

  for (final (name, answer, next) in [
    ('Find', _sample, 'field'),
    ('the Add key of an empty list', _lists([]), 'link.tasks.add'),
  ]) {
    screenTest('a first read that failed: one press, one request, and the focus goes on to $name', (core) async {
      core.server.handlers[_tasks] = (_) => refusal(409, 'upgrading');
      await openApp(core, '/tasks', me: household(core));
      expect(find.text('Server words.'), findsOneWidget);
      final held = Held();
      core.server.handlers[_tasks] = held.call;
      final before = core.server.count(_tasks);
      await core.tester.tap(byId('button.tasks.retry'));
      await core.wait();
      await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await core.wait();
      expect(core.server.count(_tasks), before + 1);
      expect(core.tester.getSemantics(byId('button.tasks.retry')), isSemantics(isEnabled: false, isFocused: true));
      held.answer(json(200, answer));
      await core.wait();
      expect(next == 'field' ? focused(core.tester) : hasRing(core.tester, byId(next)), isTrue);
    });
  }

  screenTest('a later read that failed: the list stays, and a note says why', (core) async {
    core.server.handlers[_tasks] = (_) => json(200, _sample);
    await openApp(core, '/tasks', me: household(core));
    core.server.handlers[_tasks] = (_) => refusal(409, 'upgrading');
    core.socket.say('tasks.changed');
    await core.wait(const Duration(seconds: 1));
    expect(find.text('Server words.'), findsOneWidget);
    expect(titles(core.tester, 'paused'), 'Clean the pool, Cut the hedge');
  });

  screenTest('while it reads it says so', (core) async {
    final held = Held();
    core.server.handlers[_tasks] = held.call;
    await openApp(core, '/tasks', me: household(core));
    expect(byId('loading.tasks'), findsOneWidget);
    held.answer(json(200, _sample));
    await core.wait();
    expect(byId('loading.tasks'), findsNothing);
  });
}
