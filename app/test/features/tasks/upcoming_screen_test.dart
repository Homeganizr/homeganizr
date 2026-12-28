import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/query/query_hub.dart';

import '../support.dart';
import 'entries.dart' as sent;
import 'household.dart' as home;

const _upcoming = 'GET /api/v1/upcoming';

Map<String, Object?> _recycling() => sent.upcomingEntry(
  'Recycling',
  plain: true,
  assignee: sent.member('Vera'),
  places: [sent.place('Kitchen')],
  schedule: sent.calendar({
    'pattern': 'weekdays',
    'every': 1,
    'weekdays': ['monday', 'wednesday'],
  }),
);

final _sample = sent.upcoming({
  '2026-12-03': [
    sent.upcomingEntry(
      'Vacuum',
      time: '12:30',
      schedule: sent.calendar({'pattern': 'interval', 'every': 2, 'unit': 'weeks'}),
    ),
  ],
  '2026-12-05': [sent.upcomingEntry('Lights')],
  '2026-12-07': [_recycling()],
  '2026-12-11': [sent.upcomingEntry('Boiler', deadline: true)],
  '2026-12-19': [sent.upcomingEntry('Oven', schedule: sent.afterCompletion(3, 'months'))],
  '2027-01-06': [_recycling()],
});

/// Ten rows on each of three dates.
final _long = sent.upcoming({
  for (final date in ['2026-12-03', '2026-12-05', '2026-12-07'])
    date: [for (var i = 0; i < 10; i++) sent.upcomingEntry('Task $i', plain: true)],
});

void main() {
  setUpAll(loadFonts);

  late final retry = byId('button.upcoming.retry');
  // A number stands before a space that does not break.
  Finder textIn(String row, String text) => find.descendant(
    of: byId('row.$row'),
    matching: find.byWidgetPredicate(
      (widget) => widget is RichText && widget.text.toPlainText().replaceAll('\u00a0', ' ') == text,
    ),
  );
  double topOf(Core core, String id) => core.tester.getTopLeft(byId(id)).dy;

  for (final (name, size) in [('phone', const Size(375, 2400)), ('computer', const Size(1280, 2000))]) {
    screenTest(
      'it shows the dates in the server\'s order, each with its date and how far it is, on the $name',
      size: size,
      (core) async {
        core.server.handlers[_upcoming] = (_) => json(200, _sample);
        await home.openList(core, '/upcoming', me: member());
        expect(find.text('FROM THURSDAY 3 DECEMBER 2026'), findsOneWidget);
        expect(find.text('THAT IS EVERYTHING PLANNED TO 6 JANUARY 2027.'), findsOneWidget);
        for (final (date, words) in [
          ('2026-12-03', 'Tomorrow Thursday 3 December'),
          ('2026-12-05', 'Saturday 5 December · this week'),
          ('2026-12-07', 'Monday 7 December · next week'),
          ('2026-12-19', 'Saturday 19 December · in two weeks'),
          ('2027-01-06', 'Wednesday 6 January 2027 · in five weeks'),
        ]) {
          final heading = core.tester.getSemantics(byId('heading.$date')).getSemanticsData();
          expect((heading.label, heading.headingLevel), (words, 2));
          final section = core.tester.getSemantics(byId('section.$date')).getSemanticsData();
          expect((section.label, section.role), (words, SemanticsRole.region));
          expectWordsApart(core.tester, within: byId('section.$date'));
        }
        expect(byId('section.calendar'), size.width == 1280 ? findsOneWidget : findsNothing);
      },
    );
  }

  screenTest('a row says how often, who and where; a deadline says so; no row says "Since" or "By"', (core) async {
    core.server.handlers[_upcoming] = (_) => json(200, _sample);
    await home.openList(core, '/upcoming', me: member());
    for (final (row, line) in [
      ('2026-12-03/t-Vacuum', 'Every 2 weeks'),
      ('2026-12-03/t-Vacuum', '12:30 PM'),
      ('2026-12-05/t-Lights', 'One-off'),
      ('2026-12-07/t-Recycling', 'Monday and Wednesday, every week'),
      ('2026-12-07/t-Recycling', 'Vera'),
      ('2026-12-07/t-Recycling', 'Kitchen'),
      ('2026-12-11/t-Boiler', 'Deadline · one-off'),
      ('2026-12-19/t-Oven', "Every 3 months after it's done"),
    ]) {
      expect(textIn(row, line), findsOneWidget, reason: row);
    }
    expect(find.textContaining(RegExp(r'\bSince\b|\bBy\b|late|overdue|missed|expired')), findsNothing);
  });

  screenTest('only the open occurrence has a check and Discard, and the titles line up', (core) async {
    core.server.handlers[_upcoming] = (_) => json(200, _sample);
    await home.openList(core, '/upcoming', me: member());
    expect(core.tester.getSemantics(byId('checkbox.done.2026-12-03/t-Vacuum')).label, 'Done early: Vacuum');
    expect(core.tester.getSemantics(byId('button.discard.2026-12-03/t-Vacuum')).label, 'Discard: Vacuum');
    expect(byId('checkbox.done.2026-12-07/t-Recycling'), findsNothing);
    expect(byId('button.discard.2026-12-07/t-Recycling'), findsNothing);
    expect(
      core.tester.getTopLeft(find.text('Recycling').first).dx,
      core.tester.getTopLeft(find.text('Vacuum').first).dx,
    );
  });

  screenTest('only the open occurrence says how many steps are ticked', (core) async {
    final steps = [sent.step('Hoover', ticked: true), sent.step('Mop')];
    core.server.handlers[_upcoming] = (_) => json(
      200,
      sent.upcoming({
        '2026-12-03': [sent.upcomingEntry('Clean', steps: steps)],
        '2026-12-10': [sent.upcomingEntry('Clean', steps: steps, plain: true)],
      }),
    );
    await home.openList(core, '/upcoming', me: member());
    expect(textIn('2026-12-03/t-Clean', '1/2'), findsOneWidget);
    expect(byId('row.2026-12-10/t-Clean'), findsOneWidget);
    expect(textIn('2026-12-10/t-Clean', '1/2'), findsNothing);
  });

  for (final language in ['fr', 'es']) {
    for (final size in const [Size(320, 2600), Size(1000, 2000)]) {
      screenTest('its words have room in "$language" at ${size.width.toInt()}px', size: size, (core) async {
        core.server.handlers[_upcoming] = (_) => json(200, _sample);
        await home.openList(core, '/upcoming', me: member(language: language));
        for (final date in ['2026-12-03', '2026-12-07', '2027-01-06']) {
          expectWordsApart(core.tester, within: byId('section.$date'));
        }
        if (size.width == 1000) expectWordsApart(core.tester, within: byId('section.calendar'));
      });
    }
  }

  screenTest('a later date that becomes the open occurrence is the same row and keeps the focus', (core) async {
    Object? list({required bool open}) => sent.upcoming({
      '2026-12-07': [sent.upcomingEntry('Bins', plain: !open)],
    });
    core.server.handlers[_upcoming] = (_) => json(200, list(open: false));
    await home.openList(core, '/upcoming', me: member());
    final title = byId('link.task.2026-12-07/t-Bins');
    Focus.of(core.tester.element(find.descendant(of: title, matching: find.text('Bins')))).requestFocus();
    await core.wait();
    for (final open in [true, false]) {
      core.server.handlers[_upcoming] = (_) => json(200, list(open: open));
      core.socket.say('tasks.changed');
      await core.wait();
      expect(byId('checkbox.done.2026-12-07/t-Bins'), open ? findsOneWidget : findsNothing);
      expect(core.tester.getSemantics(title), isSemantics(isFocused: true));
    }
  });

  screenTest('nothing planned says so, with the calendar still there', (core) async {
    core.server.handlers[_upcoming] = (_) => json(200, sent.upcoming({}));
    await home.openList(core, '/upcoming', me: member());
    expect(find.text('Nothing coming up'), findsOneWidget);
    expect(byId('section.calendar'), findsOneWidget);
    expect(find.textContaining('EVERYTHING PLANNED'), findsNothing);
  });

  screenTest('refused: "Try again" sends one request and keeps the focus; a later refusal keeps the list', (
    core,
  ) async {
    core.server.handlers[_upcoming] = (_) => refusal(403, 'no');
    await home.openList(core, '/upcoming', me: member());
    expect(find.text('Server words.'), findsOneWidget);
    final held = Held();
    core.server.handlers[_upcoming] = held.call;
    final before = core.server.count(_upcoming);
    await core.tester.tap(retry);
    await core.tester.tap(retry);
    await core.wait();
    expect(core.server.count(_upcoming), before + 1);
    expect(core.tester.getSemantics(retry), isSemantics(isEnabled: false, isFocused: true));
    held.answer(json(200, _sample));
    await core.wait();
    expect(retry, findsNothing);

    core.server.handlers[_upcoming] = (_) => refusal(409, 'not_ready');
    core.socket.say('tasks.changed');
    await core.wait();
    expect(find.descendant(of: byId('note.upcoming'), matching: find.text('Server words.')), findsOneWidget);
    expect(find.text('Lights'), findsOneWidget);
  });

  screenTest('it follows the live events and the window, and drops the list on leaving', (core) async {
    core.server.handlers[_upcoming] = (_) => json(200, _sample);
    final router = await home.openList(core, '/upcoming', me: member());
    for (final event in ['tasks.changed', 'places.changed', 'members.changed', 'household.changed']) {
      final before = core.server.count(_upcoming);
      core.socket.say(event);
      await core.wait();
      expect(core.server.count(_upcoming), before + 1, reason: event);
    }
    final before = core.server.count(_upcoming);
    core.container.read(queryHubProvider).windowShown();
    await core.wait();
    expect(core.server.count(_upcoming), before + 1);

    router.go('/house');
    await core.wait();
    core.server.handlers[_upcoming] = Held().call;
    router.go('/upcoming');
    await core.wait();
    expect(byId('loading.upcoming'), findsOneWidget);
    expect(find.text('Lights'), findsNothing);
  });

  coreTest('it does not turn over at midnight while it is in front', overrides: [zoneOffsetOverride(Duration.zero)], (
    core,
  ) async {
    core.server.handlers[_upcoming] = (_) => json(200, _sample);
    await home.openList(core, '/upcoming', me: member());
    final before = core.server.count(_upcoming);
    for (var hour = 0; hour < 25; hour++) {
      await core.wait(const Duration(hours: 1));
    }
    expect(core.server.count(_upcoming), before);
    await core.tester.pumpWidget(const SizedBox());
    await core.wait();
  });

  screenTest('on a phone, the heading of the date being read stays at the top, over the rows', size: phone, (
    core,
  ) async {
    core.server.handlers[_upcoming] = (_) => json(200, _long);
    await home.openList(core, '/upcoming', me: member());
    final scroll = core.tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final start = topOf(core, 'heading.2026-12-05') + scroll.pixels;
    scroll.jumpTo(start + 300);
    await core.wait();
    expect(topOf(core, 'heading.2026-12-05'), inInclusiveRange(0, 40));
    // The part of the page under the heading takes no press.
    await core.tester.tapAt(core.tester.getCenter(byId('heading.2026-12-05')));
    await core.wait();
    expect(byId('heading.2026-12-05'), findsOneWidget);
    // The next date takes its place, and never overlaps it.
    scroll.jumpTo(topOf(core, 'section.2026-12-07') + scroll.pixels - 20);
    await core.wait();
    expect(topOf(core, 'heading.2026-12-05'), lessThan(0));
    expect(topOf(core, 'section.2026-12-07'), closeTo(20, 1));
  });

  screenTest('Shift and Tab bring a row out from under the heading', size: phone, (core) async {
    core.server.handlers[_upcoming] = (_) => json(200, _long);
    await home.openList(core, '/upcoming', me: member());
    final scroll = core.tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final last = byId('link.task.2026-12-05/t-Task 9');
    Focus.of(core.tester.element(find.descendant(of: last, matching: find.text('Task 9')))).requestFocus();
    scroll.jumpTo(core.tester.getTopLeft(last).dy + scroll.pixels - 100);
    await core.wait();
    await core.tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    for (var i = 8; i >= 5; i--) {
      await core.tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await core.wait();
      final row = byId('link.task.2026-12-05/t-Task $i');
      expect(core.tester.getSemantics(row), isSemantics(isFocused: true));
      final head = core.tester.getBottomLeft(find.textContaining('5 DECEMBER').first).dy;
      expect(core.tester.getTopLeft(row).dy, greaterThan(head), reason: 'Task $i');
    }
    await core.tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  screenTest('a press on a heading that stays at the top never reaches the row under it', size: phone, (core) async {
    core.server.handlers[_upcoming] = (_) => json(200, _long);
    final router = await home.openList(core, '/upcoming', me: member());
    final scroll = core.tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final title = byId('link.task.2026-12-03/t-Task 5');
    scroll.jumpTo(scroll.pixels + core.tester.getCenter(title).dy - 30);
    await core.wait();
    await core.tester.tapAt(core.tester.getCenter(title));
    await core.wait();
    expect(addressOf(router), '/upcoming');
  });

  group('the calendar', () {
    screenTest(
      'it has whole weeks; a planned day is a key, today a link to Now, the others are texts',
      size: const Size(1280, 1200),
      (core) async {
        core.server.handlers[_upcoming] = (_) => json(200, _sample);
        final router = await home.openList(core, '/upcoming?who=none', me: member());
        final calendar = byId('section.calendar');
        final data = core.tester.getSemantics(calendar).getSemanticsData();
        expect((data.label, data.role), ('Calendar', SemanticsRole.navigation));
        expect(find.text('30 NOV TO 10 JAN'), findsOneWidget);
        expect(find.descendant(of: calendar, matching: find.text('DEC')), findsOneWidget);
        expect(core.tester.getSemantics(byId('button.calendar.2026-12-19')).label, 'Saturday 19 December 2026');
        expect(byId('button.calendar.2026-12-04'), findsNothing);
        expect(find.bySemanticsLabel('Friday 4 December 2026, nothing planned'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Tuesday 1 December|Thursday 7 January')), findsNothing);
        final today = byId('link.calendar.today');
        expect(core.tester.getSemantics(today).label, 'Today, Wednesday 2 December: open Now');
        await core.tester.tap(today);
        await core.wait();
        expect(addressOf(router), '/now?who=none');
      },
    );

    for (final reduced in [false, true]) {
      screenTest('a key moves the list and the focus to its date${reduced ? ', at once with reduced motion' : ''}', (
        core,
      ) async {
        if (reduced) {
          core.tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
            disableAnimations: true,
          );
          addTearDown(core.tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        }
        core.server.handlers[_upcoming] = (_) => json(200, _long);
        await home.openList(core, '/upcoming', me: member());
        final sideTop = topOf(core, 'filters');
        await core.tester.tap(byId('button.calendar.2026-12-05'));
        await core.wait();
        expect(core.tester.getSemantics(byId('heading.2026-12-05')), isSemantics(isFocused: true));
        expect(topOf(core, 'section.2026-12-05'), reduced ? closeTo(0, 1) : greaterThan(100));
        await core.wait(const Duration(milliseconds: 400));
        expect(topOf(core, 'section.2026-12-05'), closeTo(0, 1));
        // The filter and the calendar stay in the window.
        expect(sideTop, greaterThan(28));
        expect(topOf(core, 'filters'), closeTo(28, 1));
        // The next Tab goes on from the date, not to the calendar beside it.
        await tab(core.tester);
        await core.wait();
        expect(core.tester.getSemantics(byId('link.task.2026-12-05/t-Task 0')), isSemantics(isFocused: true));
      });
    }

    screenTest('the filter and the calendar take presses after the page has moved by more than their height', (
      core,
    ) async {
      core.server.handlers[_upcoming] = (_) => json(200, _long);
      final router = await home.openList(core, '/upcoming', me: member());
      for (final day in ['2026-12-07', '2026-12-05']) {
        await core.tester.tap(byId('button.calendar.$day'));
        await core.wait(const Duration(milliseconds: 100));
        await core.wait(const Duration(seconds: 1));
        expect(core.tester.getSemantics(byId('heading.$day')), isSemantics(isFocused: true));
      }
      await core.tester.tap(byId('choice.who.none'));
      await core.wait();
      expect(addressOf(router), '/upcoming?who=none');
    });

    screenTest('a reader gets the calendar, then the dates in their order, also after a scroll', (core) async {
      core.server.handlers[_upcoming] = (_) => json(200, _long);
      await home.openList(core, '/upcoming', me: member());
      core.tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(700);
      await core.wait();
      final order = <String>[];
      void visit(SemanticsNode node) {
        if (node.isMergedIntoParent) return;
        final id = node.getSemanticsData().identifier;
        if (id.startsWith(RegExp('heading.2|section.calendar')) ||
            (id.startsWith('link.task') && id.endsWith('Task 0'))) {
          order.add(id);
        }
        node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder).forEach(visit);
      }

      visit(_root(core));
      expect(order, [
        'section.calendar',
        for (final date in ['2026-12-03', '2026-12-05', '2026-12-07']) ...['heading.$date', 'link.task.$date/t-Task 0'],
      ]);
    });
  });
}

SemanticsNode _root(Core core) {
  var node = core.tester.getSemantics(byId('heading.page'));
  while (node.parent != null) {
    node = node.parent!;
  }
  return node;
}
