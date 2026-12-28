import 'dart:ui' show Tristate;

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/shell/shell.dart';

import '../support.dart';
import 'entries.dart' as sent;
import 'household.dart' as home;

const _now = 'GET /api/v1/now';
const _upcoming = 'GET /api/v1/upcoming';
String _post(String occurrence, String what) => 'POST /api/v1/occurrences/$occurrence/$what';

/// A server that does what it is asked. Lights (one-off) and Oven (after completion, every 2 days) are on Saturday the
/// 5th. Bins (calendar) is on three Mondays, and only the nearest can be acted on. Boiler is a deadline on the 11th, so
/// it is on Now too, under "Any time".
class _House {
  _House(this.core) {
    core.server.handlers
      ..[_now] = ((_) => json(200, now()))
      ..[_upcoming] = (_) => json(200, upcoming());
    for (final (id, next, nextId) in [
      ('o-Lights', null, null),
      ('o-Boiler', null, null),
      ('o-Oven', '2026-12-04', 'o-Oven-2'),
      ('b0', '2026-12-14', 'b1'),
      ('b1', '2026-12-21', 'b2'),
    ]) {
      for (final what in ['complete', 'discard']) {
        core.server.handlers[_post(id, what)] = (_) => act(id, next, nextId);
      }
      core.server.handlers[_post(id, 'undo')] = (_) => takeBack(id);
    }
  }

  final Core core;
  final gone = <String>{};

  ResponseBody act(String id, [String? next, String? nextId]) {
    gone.add(id);
    return json(200, {'next_date': ?next, 'next_occurrence_id': ?nextId});
  }

  ResponseBody takeBack(String id) {
    gone.remove(id);
    return noContent();
  }

  int count(String id, String what) => core.server.count(_post(id, what));

  Map<String, Object?> now() => sent.now(
    anyTime: [
      if (!gone.contains('o-Boiler')) sent.entry('Boiler', date: '2026-12-11'),
      sent.entry('Plants'),
    ],
  );

  Map<String, Object?> upcoming() {
    final weekly = sent.calendar({'pattern': 'interval', 'every': 1, 'unit': 'weeks'});
    final every2 = sent.afterCompletion(2, 'days');
    final nearest = ['b0', 'b1', 'b2'].indexWhere((id) => !gone.contains(id));
    final days = {
      '2026-12-04': [if (gone.contains('o-Oven')) sent.upcomingEntry('Oven', occurrence: 'o-Oven-2', schedule: every2)],
      '2026-12-05': [
        if (!gone.contains('o-Lights')) sent.upcomingEntry('Lights'),
        if (!gone.contains('o-Oven')) sent.upcomingEntry('Oven', schedule: every2),
      ],
      for (final (at, date) in ['2026-12-07', '2026-12-14', '2026-12-21'].indexed)
        date: [
          if (at >= nearest) sent.upcomingEntry('Bins', occurrence: 'b$at', plain: at > nearest, schedule: weekly),
        ],
      '2026-12-11': [if (!gone.contains('o-Boiler')) sent.upcomingEntry('Boiler', deadline: true)],
    };
    return sent.upcoming({
      for (final date in days.keys.toList()..sort())
        if (days[date]!.isNotEmpty) date: days[date]!,
    });
  }
}

const _lights = '2026-12-05/t-Lights';
const _oven = '2026-12-05/t-Oven';
const _boiler = '2026-12-11/t-Boiler';
const _bins7 = '2026-12-07/t-Bins';
const _bins14 = '2026-12-14/t-Bins';

void main() {
  setUpAll(loadFonts);

  Finder check(String row) => byId('checkbox.done.$row');
  Finder discard(String row) => byId('button.discard.$row');
  Finder undo(String row) => byId('button.undo.$row');
  Finder title(String row) => byId('link.task.$row');
  late final note = byId('note.actions');

  /// What a screen reader was told since the last time this was asked.
  List<String> spoken(Core core) => [for (final said in core.tester.takeAnnouncements()) said.message];
  Finder rowNote(String row) => byId('note.row.$row');

  /// Brings it into view as the app does. `ensureVisible` would leave it under the heading that stays at the top.
  Future<void> press(Core core, Finder finder) async {
    core.tester.renderObject(finder).showOnScreen();
    await core.wait();
    await core.tester.tap(finder);
    await core.wait();
  }

  /// Until the row that waits has folded away.
  Future<void> waitItOut(Core core) async {
    await core.wait(const Duration(seconds: 6));
    await core.wait(const Duration(seconds: 1));
  }

  void expectFocus(Core core, Finder finder) => expect(
    core.tester.getSemantics(finder).getSemanticsData().flagsCollection.isFocused,
    Tristate.isTrue,
    reason: '$finder',
  );

  for (final (action, key, word) in [('complete', check, 'Done'), ('discard', discard, 'Discarded')]) {
    screenTest('$action: two presses send one request; the row waits with Undo, then goes with its focus', (
      core,
    ) async {
      final house = _House(core);
      await home.openList(core, '/upcoming', me: member());
      await core.tester.tap(key(_lights));
      await core.tester.tap(key(_lights), warnIfMissed: false);
      await core.wait();
      expect(house.count('o-Lights', action), 1);
      expect(find.text(word), findsOneWidget);
      expect(linksIn(core.tester, byId('section.2026-12-05')), ['Lights', 'Oven']);
      expectFocus(core, action == 'complete' ? check(_lights) : undo(_lights));
      expect(find.textContaining('Next one on'), findsNothing);
      await waitItOut(core);
      expect(linksIn(core.tester, byId('section.2026-12-05')), ['Oven']);
      expectFocus(core, check(_oven));
    });

    screenTest('$action, then Undo twice: one request, back in its place and busy, and the focus where it was', (
      core,
    ) async {
      final house = _House(core);
      final held = Held();
      core.server.handlers[_post('o-Lights', 'undo')] = held.call;
      await home.openList(core, '/upcoming', me: member());
      await press(core, key(_lights));
      await core.tester.pump(const Duration(seconds: 1));
      await core.tester.tap(undo(_lights));
      await core.tester.tap(undo(_lights), warnIfMissed: false);
      await core.wait();
      expect(held.waiting, 1);
      expect(linksIn(core.tester, byId('section.2026-12-05')), ['Lights', 'Oven']);
      expect(core.tester.getSemantics(check(_lights)), isSemantics(isChecked: false, isEnabled: false));
      expectFocus(core, key(_lights));
      held.answer(house.takeBack('o-Lights'));
      await core.wait();
      expect(core.tester.getSemantics(check(_lights)), isSemantics(isEnabled: true));
    });
  }

  screenTest('a calendar task done early: the following date gets the check, and Undo turns it back', (core) async {
    final house = _House(core);
    final held = Held();
    core.server.handlers[_post('b0', 'undo')] = held.call;
    await home.openList(core, '/upcoming', me: member());
    expect(check(_bins14), findsNothing);
    await press(core, check(_bins7));
    expect(find.text('Next one on Mon 14 Dec.'), findsOneWidget);
    expect(spoken(core), ['Bins marked done. Undo is available for a few seconds.', 'Next one on Mon 14 Dec.']);
    expect(check(_bins14), findsOneWidget);
    expect(undo(_bins7), findsOneWidget);

    await core.tester.pump(const Duration(seconds: 1));
    await press(core, undo(_bins7));
    // At once, before the server has answered.
    expect(spoken(core), ['Bins is back on the list.']);
    expect(check(_bins7), findsOneWidget);
    expect(check(_bins14), findsNothing);
    expect(title(_bins14), findsOneWidget);
    expectFocus(core, check(_bins7));
    held.answer(house.takeBack('b0'));
    await core.wait();
    expect(check(_bins7), findsOneWidget);
    expect(check(_bins14), findsNothing);
  });

  screenTest('the following date keeps the focus on its title when it gets the check and when it turns back', (
    core,
  ) async {
    final house = _House(core);
    await home.openList(core, '/upcoming', me: member());
    Focus.of(core.tester.element(find.descendant(of: title(_bins14), matching: find.text('Bins')))).requestFocus();
    await core.wait();
    // Done, then undone, in another window.
    for (final change in [() => house.act('b0'), () => house.takeBack('b0')]) {
      change();
      core.socket.say('tasks.changed');
      await core.wait();
      expect(check(_bins14), house.gone.isEmpty ? findsNothing : findsOneWidget);
      expectFocus(core, title(_bins14));
    }
  });

  screenTest('a task that repeats after completion: the next one comes on its date, and leaves with Undo', (
    core,
  ) async {
    _House(core);
    await home.openList(core, '/upcoming', me: member());
    await press(core, check(_oven));
    expect(find.text('Next one on Fri 4 Dec.'), findsOneWidget);
    expect(byId('section.2026-12-04'), findsOneWidget);
    await core.tester.pump(const Duration(seconds: 1));
    await press(core, undo(_oven));
    expect(byId('section.2026-12-04'), findsNothing);
    expect(linksIn(core.tester, byId('section.2026-12-05')), ['Lights', 'Oven']);
  });

  screenTest('the last row of a date takes the date with it, and the focus goes to the title of the page', (
    core,
  ) async {
    _House(core);
    await home.openList(core, '/upcoming', me: member());
    await press(core, check(_boiler));
    expect(byId('button.calendar.2026-12-11'), findsOneWidget);
    await waitItOut(core);
    expect(byId('section.2026-12-11'), findsNothing);
    expect(byId('button.calendar.2026-12-11'), findsNothing);
    expectFocus(core, byId('heading.page'));
  });

  screenTest('the focus that comes to a row on a phone is clear of the heading of its date', size: phone, (core) async {
    core.server.handlers
      ..[_upcoming] = ((_) => json(
        200,
        sent.upcoming({
          '2026-12-05': [for (var i = 0; i < 9; i++) sent.upcomingEntry('Task$i')],
        }),
      ))
      ..[_post('o-Task8', 'complete')] = (_) {
        core.server.handlers[_upcoming] = (_) => json(
          200,
          sent.upcoming({
            '2026-12-05': [for (var i = 0; i < 8; i++) sent.upcomingEntry('Task$i')],
          }),
        );
        return json(200, <String, Object?>{});
      };
    await home.openList(core, '/upcoming', me: member());
    await press(core, check('2026-12-05/t-Task8'));
    final scroll = core.tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    // The row before it is under the heading.
    scroll.jumpTo(scroll.pixels + core.tester.getTopLeft(check('2026-12-05/t-Task7')).dy - 10);
    await waitItOut(core);
    expectFocus(core, check('2026-12-05/t-Task7'));
    expect(
      core.tester.getTopLeft(check('2026-12-05/t-Task7')).dy,
      greaterThan(core.tester.getBottomLeft(find.textContaining('5 DECEMBER').first).dy),
    );
  });

  for (final (code, status, words) in [('unavailable', 503, 'Server words.'), ('occurrence_not_open', 409, null)]) {
    screenTest('a refusal with $code: ${words ?? 'no note'}, and the row is as the server has it', (core) async {
      final house = _House(core);
      core.server.handlers[_post('o-Lights', 'complete')] = (_) {
        if (words == null) house.gone.add('o-Lights');
        return refusal(status, code);
      };
      await home.openList(core, '/upcoming', me: member());
      await press(core, check(_lights));
      expect(undo(_lights), findsNothing);
      expect(title(_lights), words == null ? findsNothing : findsOneWidget);
      expect(rowNote(_lights), words == null ? findsNothing : findsOneWidget);
      if (words == null) return;
      expect(find.descendant(of: rowNote(_lights), matching: find.text(words)), findsOneWidget);
      expect(find.descendant(of: note, matching: find.byType(RichText)), findsNothing);
      // Long enough after the first press to be no second click.
      await core.wait(const Duration(seconds: 1));
      await press(core, check(_oven));
      expect(rowNote(_lights), findsNothing);
    });
  }

  screenTest('too late to undo: a plain note where the row was, and the row goes', (core) async {
    _House(core);
    core.server.handlers[_post('o-Lights', 'undo')] = (_) => refusal(409, 'cannot_undo');
    await home.openList(core, '/upcoming', me: member());
    await press(core, check(_lights));
    await core.tester.pump(const Duration(seconds: 1));
    await press(core, undo(_lights));
    expect(
      find.descendant(of: rowNote(_lights), matching: find.text('It is too late to undo that now.')),
      findsOneWidget,
    );
    expect(find.text('It is too late to undo that now.'), findsOneWidget);
    expect(title(_lights), findsNothing);
  });

  group('with Now', () {
    // What is outside the window does not exist for a screen reader.
    const tall = Size(1280, 2000);

    /// Goes there and waits for the list, so that a row that is not there is not merely a list that has not come.
    Future<void> go(Core core, GoRouter router, String to) async {
      router.go(to);
      await core.wait();
      // The read starts after the first frame of the screen, and its request leaves with the next moment.
      await core.wait();
      expect(title(to == '/now' ? 'o-Plants' : _lights), findsOneWidget);
    }

    for (final (from, to, start, other) in [
      ('/now', '/upcoming', 'o-Boiler', _boiler),
      ('/upcoming', '/now', _boiler, 'o-Boiler'),
    ]) {
      screenTest('done on $from: it is not on $to, also while its answer and a read are on their way', size: tall, (
        core,
      ) async {
        final house = _House(core);
        final done = Held();
        core.server.handlers[_post('o-Boiler', 'complete')] = done.call;
        final router = await home.openList(core, from, me: member());
        if (to == '/now') {
          // A copy of Now from before is kept.
          await go(core, router, to);
          await go(core, router, from);
        }
        await press(core, check(start));
        await go(core, router, to);
        expect(title(other), findsNothing);
        expect(house.count('o-Boiler', 'complete'), 1);
        // This read starts before the answer, and lands after it with the old list.
        final read = Held();
        final key = to == '/now' ? _now : _upcoming;
        final old = to == '/now' ? house.now() : house.upcoming();
        core.server.handlers[key] = read.call;
        core.socket.say('tasks.changed');
        await core.wait();
        done.answer(house.act('o-Boiler'));
        read.answer(json(200, old));
        await core.wait();
        expect(title(other), findsNothing);
        read.answer(json(200, to == '/now' ? house.now() : house.upcoming()));
        await core.wait();
        expect(title(other), findsNothing);
      });

      screenTest(
        'refused after the member went from $from to $to: the open screen says so and has the row',
        size: tall,
        (core) async {
          _House(core);
          final done = Held();
          core.server.handlers[_post('o-Boiler', 'complete')] = done.call;
          final router = await home.openList(core, from, me: member());
          await press(core, check(start));
          await go(core, router, to);
          expect(title(other), findsNothing);
          done.answer(refusal(429, 'too_many_requests'));
          await core.wait();
          expect(find.descendant(of: rowNote(other), matching: find.text('Server words.')), findsOneWidget);
          expect(core.tester.getSemantics(check(other)), isSemantics(isEnabled: true, isChecked: false));
        },
      );
    }

    screenTest(
      'undone on Now: it is busy on Upcoming until the server has answered, and cannot be sent again',
      size: tall,
      (core) async {
        final house = _House(core);
        final held = Held();
        core.server.handlers[_post('o-Boiler', 'undo')] = held.call;
        final router = await home.openList(core, '/now', me: member());
        await press(core, check('o-Boiler'));
        await core.tester.pump(const Duration(seconds: 1));
        await press(core, undo('o-Boiler'));
        // The server has carried it out, and its answer has not come.
        house.gone.clear();
        await go(core, router, '/upcoming');
        expect(core.tester.getSemantics(check(_boiler)), isSemantics(isEnabled: false));
        await press(core, check(_boiler));
        expect(house.count('o-Boiler', 'complete'), 1);
        held.answer(noContent());
        await core.wait();
        expect(core.tester.getSemantics(check(_boiler)), isSemantics(isEnabled: true));
      },
    );
  });

  group('the filter', () {
    Future<void> open(Core core, String path) async {
      final me = home.household(core);
      core.server.handlers[_upcoming] = (_) => json(
        200,
        sent.upcoming({
          '2026-12-05': [
            sent.upcomingEntry('Mow', assignee: {'id': home.sam, 'name': 'Sam', 'colour': 'lime'}),
            sent.upcomingEntry('Cook', assignee: {'id': home.alex, 'name': 'Alex', 'colour': 'lime'}),
          ],
          '2026-12-07': [
            sent.upcomingEntry('Sweep', places: [sent.place('Garage', id: home.garage)]),
          ],
        }),
      );
      core.server.handlers[_post('o-Mow', 'complete')] = (_) => json(200, <String, Object?>{});
      await openApp(core, path, me: me);
    }

    screenTest('hides rows, their dates and their keys in the calendar, but never a row that waits', (core) async {
      await open(core, '/upcoming?who=me');
      expect(linksIn(core.tester, byId('section.2026-12-05')), ['Mow']);
      expect(byId('section.2026-12-07'), findsNothing);
      expect(byId('button.calendar.2026-12-07'), findsNothing);
      await press(core, check('2026-12-05/t-Mow'));
      await press(core, byId('choice.who.none'));
      expect(linksIn(core.tester, byId('section.2026-12-05')), ['Mow']);
      expect(linksIn(core.tester, byId('section.2026-12-07')), ['Sweep']);
    });

    screenTest('that leaves nothing has its own words, and "Show everything" clears it', (core) async {
      await open(core, '/upcoming?who=${home.robin}');
      expect(find.text('Nothing coming up here'), findsOneWidget);
      expect(byId('section.calendar'), findsOneWidget);
      await press(core, byId('button.filters.show-everything'));
      expect(byId('section.2026-12-05'), findsOneWidget);
      expectFocus(core, byId('choice.who.all'));
    });

    for (final (name, size) in [('computer', computer), ('phone', phone)]) {
      screenTest('stands above ${name == 'phone' ? 'the list' : 'the calendar'} on the $name', size: size, (
        core,
      ) async {
        await open(core, '/upcoming');
        final below = byId(name == 'phone' ? 'section.2026-12-05' : 'section.calendar');
        final panel = core.tester.getRect(byId('filters'));
        expect(panel.bottom, lessThanOrEqualTo(core.tester.getTopLeft(below).dy));
        expect(panel.left, core.tester.getTopLeft(below).dx);
      });
    }
  });

  screenTest('a title opens the editor, which returns here with the filter, also after a save for a later day', (
    core,
  ) async {
    _House(core);
    final router = await home.openList(core, '/upcoming?who=none', me: member());
    await press(core, title(_lights));
    expect(addressOf(router), '/tasks/t-Lights');
    returnFromEditor(
      core.tester.element(find.byType(ShellPage)),
      EditorOrigin.of(router.state),
      savedFor: '2026-12-11',
    );
    await core.wait();
    expect(addressOf(router), '/upcoming?who=none');
  });

  screenTest('"Try again" that works gives the focus to the title of the page', (core) async {
    final house = _House(core);
    core.server.handlers[_upcoming] = (_) => refusal(403, 'no');
    await home.openList(core, '/upcoming', me: member());
    core.server.handlers[_upcoming] = (_) => json(200, house.upcoming());
    await press(core, byId('button.upcoming.retry'));
    expect(title(_lights), findsOneWidget);
    expectFocus(core, byId('heading.page'));
  });
}
