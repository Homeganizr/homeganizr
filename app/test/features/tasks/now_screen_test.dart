import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';
import 'entries.dart' as sent;
import 'household.dart' as home;

const _now = 'GET /api/v1/now';

final _sample = sent.now(
  dueToday: [
    sent.entry(
      'Recycling',
      date: '2026-12-02',
      time: '20:30',
      assignee: sent.member('Vera'),
      places: [sent.place('Kitchen')],
    ),
    sent.entry('Bins', schedule: sent.afterCompletion(2, 'weeks'), date: '2026-12-02'),
  ],
  stillOpen: [
    sent.entry('Filter', date: '2026-11-28'),
    sent.entry('Gutters', schedule: sent.afterCompletion(1, 'months'), date: '2026-11-29'),
  ],
  anyTime: [
    sent.entry('Boiler', date: '2026-12-11'),
    sent.entry('Plants'),
  ],
);

void main() {
  setUpAll(loadFonts);

  Finder textIn(String row, String text) => find.descendant(of: byId('row.o-$row'), matching: find.text(text));
  late final retry = byId('button.now.retry');

  for (final (name, size) in [('phone', const Size(375, 1400)), ('computer', computer)]) {
    screenTest('it shows the household\'s day, the three sections and the server\'s order, on the $name', size: size, (
      core,
    ) async {
      core.server.handlers[_now] = (_) => json(200, _sample);
      await home.openList(core, '/now', me: member());
      expect(find.text('WEDNESDAY 2 DECEMBER 2026'), findsOneWidget);
      expect(find.text('WEDNESDAY'), findsOneWidget);
      for (final (id, label, level) in [('page', 'Now', 1), ('today', 'Today', 2), ('open', 'Still open', 2)]) {
        final heading = core.tester.getSemantics(byId('heading.$id')).getSemanticsData();
        expect((heading.label, heading.headingLevel), (label, level));
      }
      expect(linksIn(core.tester, byId('section.today')), ['Recycling', 'Bins']);
      expect(linksIn(core.tester, byId('section.open')), ['Filter', 'Gutters']);
      expect(linksIn(core.tester, byId('section.any')), ['Boiler', 'Plants']);
      final beside =
          core.tester.getTopLeft(byId('heading.open')).dy == core.tester.getTopLeft(byId('heading.today')).dy;
      expect(beside, size == computer);
      for (final section in ['today', 'open', 'any']) {
        expectWordsApart(core.tester, within: byId('section.$section'));
      }
    });
  }

  screenTest('a row says when, how often, who and where, and never how many days ago', (core) async {
    core.server.handlers[_now] = (_) => json(200, _sample);
    await home.openList(core, '/now', me: member());
    for (final (row, line) in [
      ('Recycling', 'One-off'),
      ('Bins', "Every 2 weeks after it's done"),
      ('Filter', 'Since Sat 28 Nov · one-off'),
      ('Gutters', "Since Sun 29 Nov · every month after it's done"),
      ('Boiler', 'By Fri 11 Dec · one-off'),
      ('Plants', 'Whenever · one-off'),
    ]) {
      expect(textIn(row, line), findsOneWidget, reason: row);
    }
    expect(textIn('Recycling', '8:30 PM'), findsOneWidget);
    expect(textIn('Recycling', 'Vera'), findsOneWidget);
    expect(textIn('Recycling', 'Kitchen'), findsOneWidget);
    expect(find.textContaining(RegExp(r'late|overdue|missed|expired|days? ago', caseSensitive: false)), findsNothing);
  });

  screenTest('a row names up to three places, then two and how many more, which a screen reader names', (core) async {
    Map<String, Object?> at(String title, List<String> names) =>
        sent.entry(title, places: [for (final name in names) sent.place(name)]);
    core.server.handlers[_now] = (_) => json(
      200,
      sent.now(
        dueToday: [
          at('Three', ['Kitchen', 'Bath', 'Hall']),
          at('Four', ['Kitchen', 'Bath', 'Hall', 'Attic']),
        ],
      ),
    );
    await home.openList(core, '/now', me: member());
    for (final name in ['Kitchen', 'Bath', 'Hall']) {
      expect(textIn('Three', name), findsOneWidget, reason: name);
    }
    expect(textIn('Four', 'Kitchen'), findsOneWidget);
    expect(textIn('Four', 'Bath'), findsOneWidget);
    expect(textIn('Four', 'Hall'), findsNothing);
    expect(textIn('Four', '+2'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Hall, Attic')), findsOneWidget);
  });

  screenTest('a row says how many of its steps are ticked, and nothing when it has none', (core) async {
    core.server.handlers[_now] = (_) => json(
      200,
      sent.now(
        dueToday: [
          sent.entry('Clean', steps: [sent.step('Hoover', ticked: true), sent.step('Mop'), sent.step('Dust')]),
          sent.entry('Bins'),
        ],
      ),
    );
    await home.openList(core, '/now', me: member());
    expect(textIn('Clean', '1/3'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Steps ticked: 1 of 3')), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d/\d')), findsOneWidget);
  });

  screenTest('each Done control is a checkbox with the title of its task in its name', (core) async {
    core.server.handlers[_now] = (_) => json(200, _sample);
    await home.openList(core, '/now', me: member());
    for (final name in ['Recycling', 'Bins', 'Filter', 'Gutters', 'Boiler', 'Plants']) {
      expect(
        core.tester.getSemantics(byId('checkbox.done.o-$name')),
        isSemantics(label: 'Done: $name', value: '', hasCheckedState: true, isChecked: false, hasToggledState: false),
      );
    }
  });

  screenTest('a title opens its task', (core) async {
    core.server.handlers[_now] = (_) => json(200, _sample);
    final router = await home.openList(core, '/now', me: member());
    await core.tester.ensureVisible(byId('link.task.o-Plants'));
    await core.wait();
    await core.tester.tap(byId('link.task.o-Plants'));
    await core.wait();
    expect(addressOf(router), '/tasks/t-Plants');
  });

  screenTest('nothing for today: Today stays and says so, the empty sections go', (core) async {
    core.server.handlers[_now] = (_) => json(200, sent.now());
    await home.openList(core, '/now', me: member());
    expect(find.text('Nothing planned for today'), findsOneWidget);
    expect(byId('heading.today'), findsOneWidget);
    expect(byId('heading.open'), findsNothing);
    expect(byId('heading.any'), findsNothing);
  });

  screenTest('it follows the live events, and keeps the list meanwhile', (core) async {
    final held = Held();
    core.server.handlers[_now] = held.call;
    await home.openList(core, '/now', me: member());
    expect(byId('loading.now'), findsOneWidget);
    held.answer(json(200, _sample));
    await core.wait();
    expect(byId('loading.now'), findsNothing);

    for (final (index, event) in ['tasks.changed', 'places.changed', 'members.changed', 'household.changed'].indexed) {
      core.socket.say(event);
      await core.wait();
      expect(held.waiting, 1, reason: event);
      expect(byId('heading.today'), findsOneWidget);
      held.answer(json(200, sent.now(dueToday: [sent.entry('Task $index')])));
      await core.wait();
      expect(find.text('Task $index'), findsOneWidget);
    }
  });

  screenTest('a first read that failed: "Try again" keeps the focus, and two presses send one request', (core) async {
    core.server.handlers[_now] = (_) => refusal(403, 'no');
    await home.openList(core, '/now', me: member());
    expect(find.text('Server words.'), findsOneWidget);

    final held = Held();
    core.server.handlers[_now] = held.call;
    final before = core.server.count(_now);
    await core.tester.tap(retry);
    await core.tester.tap(retry);
    await core.wait();
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    expect(core.server.count(_now), before + 1);
    expect(core.tester.getSemantics(retry), isSemantics(isEnabled: false, isFocused: true));
    expect(find.text('Server words.'), findsOneWidget);

    held.answer(json(200, _sample));
    await core.wait();
    expect(retry, findsNothing);
    expect(find.text('Recycling'), findsOneWidget);
  });

  screenTest('a later read that failed: the list stays, and a note above it says why', (core) async {
    core.server.handlers[_now] = (_) => json(200, _sample);
    await home.openList(core, '/now', me: member());
    core.server.handlers[_now] = (_) => refusal(409, 'not_ready');
    core.socket.say('tasks.changed');
    await core.wait();
    expect(find.descendant(of: byId('note.now'), matching: find.text('Server words.')), findsOneWidget);
    expect(find.text('Recycling'), findsOneWidget);
    core.server.handlers[_now] = (_) => json(200, _sample);
    await core.tester.tap(retry);
    await core.wait();
    expect(retry, findsNothing);
  });

  screenTest('coming back from another screen shows the last list at once and reads again', (core) async {
    core.server.handlers[_now] = (_) => json(200, _sample);
    final router = await home.openList(core, '/now', me: member());
    router.go('/upcoming');
    await core.wait();
    final held = Held();
    core.server.handlers[_now] = held.call;
    router.go('/now');
    await core.tester.pump();
    expect(find.text('Recycling'), findsOneWidget);
    await core.wait();
    expect(held.waiting, 1);
    held.answer(json(200, sent.now()));
    await core.wait();
    expect(find.text('Recycling'), findsNothing);
  });

  screenTest('each section is a named region that holds a list of rows', (core) async {
    core.server.handlers[_now] = (_) => json(200, _sample);
    await home.openList(core, '/now', me: member());
    final section = core.tester.getSemantics(byId('section.open'));
    expect(section.getSemanticsData().role, SemanticsRole.region);
    expect(section.label, 'Still open');
    final row = core.tester.getSemantics(byId('row.o-Filter'));
    expect(row.parent!.getSemanticsData().role, SemanticsRole.listItem);
    expect(row.parent!.parent!.getSemanticsData().role, SemanticsRole.list);
  });
}
