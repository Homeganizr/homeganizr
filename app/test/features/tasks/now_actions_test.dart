import 'dart:ui' show Tristate;

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/design/design.dart';
import 'package:homeganizr/features/tasks/task_filters.dart';
import 'package:homeganizr/shell/shell.dart';

import '../support.dart';
import 'entries.dart' as sent;
import 'household.dart' as home;

const _now = 'GET /api/v1/now';

/// Now with three rows still open (A, B, C), one for today (T) and one at any time (P), and a server that does what it
/// is asked.
class _House {
  _House(this.core, {this.schedule = sent.oneOff}) {
    core.server.handlers[_now] = (_) => json(200, now());
    for (final name in ['T', 'A', 'B', 'C', 'P']) {
      core.server.handlers
        ..[_post(name, 'complete')] = ((_) => _act(name))
        ..[_post(name, 'discard')] = ((_) => _act(name))
        ..[_post(name, 'undo')] = (_) {
          gone.remove(name);
          return noContent();
        };
    }
  }

  final Core core;
  final Map<String, Object?> schedule;
  final gone = <String>{};
  String? next;
  List<Object?> steps = const [];
  Map<String, List<String>> groups = {
    'today': ['T'],
    'open': ['A', 'B', 'C'],
    'any': ['P'],
  };

  static String _post(String name, String what) => 'POST /api/v1/occurrences/o-$name/$what';
  int count(String name, String what) => core.server.count(_post(name, what));
  void answer(String name, String what, Handler handler) => core.server.handlers[_post(name, what)] = handler;

  ResponseBody _act(String name) {
    gone.add(name);
    return json(200, {'next_date': ?next, if (next != null) 'next_occurrence_id': 'o-$name-next'});
  }

  Map<String, Object?> now({String today = '2026-12-02'}) {
    List<Object?> rows(String group) => [
      for (final name in groups[group]!)
        if (!gone.contains(name)) sent.entry(name, schedule: schedule, date: '2026-12-02', steps: steps),
    ];
    return sent.now(today: today, dueToday: rows('today'), stillOpen: rows('open'), anyTime: rows('any'));
  }
}

void main() {
  setUpAll(loadFonts);

  Finder check(String name) => byId('checkbox.done.o-$name');
  Finder discard(String name) => byId('button.discard.o-$name');
  Finder undo(String name) => byId('button.undo.o-$name');
  late final note = byId('note.actions');
  Finder rowNote(String name) => byId('note.row.o-$name');

  Future<void> press(Core core, Finder finder) async {
    await core.tester.tap(finder);
    await core.wait();
  }

  bool isFocused(Core core, Finder finder) =>
      core.tester.getSemantics(finder).getSemanticsData().flagsCollection.isFocused == Tristate.isTrue;
  void expectFocus(Core core, Finder finder) => expect(isFocused(core, finder), isTrue, reason: '$finder');

  /// What a screen reader was told since the last time this was asked.
  List<String> spoken(Core core) => [for (final said in core.tester.takeAnnouncements()) said.message];

  for (final (action, start, key, word, name) in [
    ('complete', 'check', check, 'Done', 'Undo done: B'),
    ('discard', 'Discard', discard, 'Discarded', 'Undo discard: B'),
  ]) {
    screenTest('$start: one request for two presses, the row waits 6 seconds in its place and folds away', (
      core,
    ) async {
      final house = _House(core);
      await home.openList(core, '/now', me: member());
      await core.tester.tap(key('B'));
      await core.tester.tap(key('B'), warnIfMissed: false);
      await core.wait();
      expect(house.count('B', action), 1);
      expect(find.text(word), findsOneWidget);
      expect(core.tester.getSemantics(undo('B')).label, name);
      expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
      // The check stays. The Discard key is gone, and Undo takes its place.
      expectFocus(core, action == 'complete' ? check('B') : undo('B'));
      expect(discard('B'), findsNothing);

      await core.wait(const Duration(milliseconds: 5900));
      expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
      await core.wait(const Duration(milliseconds: 200));
      await core.wait(const Duration(milliseconds: 300));
      expect(linksIn(core.tester, byId('section.open')), ['A', 'C']);
      expectFocus(core, check('C'));
      expect(house.count('B', 'undo'), 0);
    });

    screenTest('$start, then Undo: back at once in its place and busy, one request, and the focus where it was', (
      core,
    ) async {
      final house = _House(core);
      final held = Held();
      await home.openList(core, '/now', me: member());
      await press(core, key('B'));
      house.answer('B', 'undo', held.call);
      await core.tester.pump(const Duration(seconds: 1));
      await core.tester.tap(undo('B'));
      await core.tester.tap(undo('B'), warnIfMissed: false);
      await core.wait();
      expect(held.waiting, 1);
      expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
      expect(undo('B'), findsNothing);
      expect(core.tester.getSemantics(check('B')), isSemantics(isChecked: false, isEnabled: false));
      expectFocus(core, key('B'));
      await core.tester.pump(const Duration(seconds: 1));
      await press(core, check('B'));
      expect(house.count('B', 'complete'), action == 'complete' ? 1 : 0);

      house.gone.remove('B');
      held.answer(noContent());
      await core.wait();
      expect(core.tester.getSemantics(check('B')), isSemantics(isEnabled: true));
      await core.wait(const Duration(seconds: 10));
      expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
    });
  }

  screenTest('a row that waits does not say which steps were left; Undo brings the ticks back', (core) async {
    final house = _House(core)..steps = [sent.step('Hoover', ticked: true), sent.step('Mop')];
    await home.openList(core, '/now', me: member());
    final count = find.descendant(of: byId('row.o-B'), matching: find.text('1/2'));
    expect(count, findsOneWidget);
    await press(core, check('B'));
    expect(undo('B'), findsOneWidget);
    expect(count, findsNothing);
    await core.wait(const Duration(seconds: 1));
    await press(core, undo('B'));
    await core.wait();
    expect(house.count('B', 'undo'), 1);
    expect(count, findsOneWidget);
  });

  screenTest('with the keyboard: Space on the check, Enter on Undo', (core) async {
    final house = _House(core);
    await home.openList(core, '/now', me: member());
    for (var i = 0; i < 40 && !isFocused(core, check('A')); i++) {
      await tab(core.tester);
    }
    await core.tester.sendKeyEvent(LogicalKeyboardKey.space);
    await core.wait();
    expect(house.count('A', 'complete'), 1);
    expectFocus(core, check('A'));
    // Over the title.
    await tab(core.tester);
    await tab(core.tester);
    expectFocus(core, undo('A'));
    await core.tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await core.wait();
    expect(house.count('A', 'undo'), 1);
    expectFocus(core, check('A'));
  });

  screenTest('a double click never presses the key that comes under the pointer', (core) async {
    final house = _House(core);
    await home.openList(core, '/now', me: member());
    final at = core.tester.getCenter(discard('B'));
    await core.tester.tapAt(at);
    await core.wait();
    // The Undo key, moved under the pointer.
    await core.tester.tapAt(at);
    await core.wait();
    expect(house.count('B', 'undo'), 0);
    expect(undo('B'), findsOneWidget);
  });

  screenTest('two rows that wait keep the order of the server, also when one comes back', (core) async {
    _House(core);
    await home.openList(core, '/now', me: member());
    await press(core, discard('B'));
    await press(core, check('A'));
    expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
    await press(core, undo('B'));
    expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
  });

  group('a repeating task', () {
    final weekly = sent.afterCompletion(1, 'weeks');

    screenTest('says when the next one is, in the row and once to a screen reader', (core) async {
      final house = _House(core, schedule: weekly)..next = '2027-01-04';
      final held = Held();
      house.answer('A', 'complete', held.call);
      await home.openList(core, '/now', me: member());
      await press(core, check('A'));
      await core.wait(const Duration(milliseconds: 50));
      expect(find.textContaining('Next one on'), findsNothing);
      expect(spoken(core), ['A marked done. Undo is available for a few seconds.']);
      held.answer(json(200, {'next_date': '2027-01-04', 'next_occurrence_id': 'o-A-next'}));
      await core.wait();
      await core.wait(const Duration(milliseconds: 50));
      expect(find.text('Next one on Mon 4 Jan 2027.'), findsOneWidget);
      expect(spoken(core), ['Next one on Mon 4 Jan 2027.']);
      await press(core, undo('A'));
      await core.wait(const Duration(milliseconds: 50));
      expect(find.textContaining('Next one on'), findsNothing);
      expect(spoken(core), ['A is back on the list.']);
    });

    screenTest('says nothing more when nothing follows', (core) async {
      _House(core, schedule: weekly);
      await home.openList(core, '/now', me: member());
      await press(core, check('A'));
      expect(find.textContaining('Next one on'), findsNothing);
    });
  });

  screenTest('a date that comes after something newer was said shows in its row and is not said', (core) async {
    final house = _House(core, schedule: sent.afterCompletion(1, 'weeks'));
    final held = Held();
    house.answer('A', 'complete', held.call);
    await home.openList(core, '/now', me: member());
    await press(core, check('A'));
    await press(core, discard('B'));
    expect(spoken(core), [
      'A marked done. Undo is available for a few seconds.',
      'B discarded. Undo is available for a few seconds.',
    ]);
    held.answer(json(200, {'next_date': '2027-01-04', 'next_occurrence_id': 'o-A-next'}));
    await core.wait();
    expect(find.text('Next one on Mon 4 Jan 2027.'), findsOneWidget);
    expect(spoken(core), isEmpty);
  });

  group('a refusal', () {
    for (final (code, status, words) in [
      ('too_many_requests', 429, 'Server words.'),
      ('unavailable', 503, 'Server words.'),
      ('internal', 500, 'That did not work. Try again in a moment.'),
      ('occurrence_not_open', 409, null),
      ('occurrence_not_found', 404, null),
    ]) {
      screenTest('of a discard with $code says ${words ?? 'nothing'}, and the row is as the server has it', (
        core,
      ) async {
        final house = _House(core);
        house.answer('B', 'discard', (_) {
          if (words == null) house.gone.add('B');
          return refusal(status, code);
        });
        await home.openList(core, '/now', me: member());
        final reads = core.server.count(_now);
        await press(core, discard('B'));
        expect(core.server.count(_now), reads + 1);
        expect(undo('B'), findsNothing);
        expect(linksIn(core.tester, byId('section.open')), words == null ? ['A', 'C'] : ['A', 'B', 'C']);
        // The note stands at the row, not above the list, and is said once.
        expect(find.descendant(of: note, matching: find.byType(RichText)), findsNothing);
        expect(rowNote('B'), words == null ? findsNothing : findsOneWidget);
        if (words != null) {
          expect(find.descendant(of: rowNote('B'), matching: find.text(words)), findsOneWidget);
          expect(core.tester.getTopLeft(rowNote('B')).dy, greaterThan(core.tester.getBottomLeft(discard('B')).dy));
          expect(core.tester.getTopLeft(rowNote('B')).dy, lessThan(core.tester.getTopLeft(check('C')).dy));
          expect(spoken(core).where((said) => said == words), hasLength(1));
        }
        expectFocus(core, words == null ? check('C') : discard('B'));
        // The next action takes the note away.
        await press(core, check('A'));
        expect(rowNote('B'), findsNothing);
      });
    }

    screenTest('of a press just above the bar of a phone brings its note into view', size: phone, (core) async {
      final house = _House(core);
      house.answer('B', 'complete', (_) => refusal(429, 'too_many_requests'));
      await home.openList(core, '/now', me: member());
      final bar = core.tester.getTopLeft(byId('link.nav.now')).dy;
      final page = core.tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      page.jumpTo(page.pixels + core.tester.getBottomLeft(byId('row.o-B')).dy - bar + ArcadeSpace.s2);
      await core.wait();
      await core.tester.tap(check('B'));
      await core.wait();
      expect(core.tester.getBottomLeft(rowNote('B')).dy, lessThanOrEqualTo(bar));
      expect(core.tester.getTopLeft(rowNote('B')).dy, greaterThanOrEqualTo(0));
    });

    screenTest('of an undo that is too late says so where the row was, once, and the row goes', size: phone, (
      core,
    ) async {
      final house = _House(core)..answer('B', 'undo', (_) => refusal(409, 'cannot_undo'));
      await home.openList(core, '/now', me: member());
      await core.tester.ensureVisible(check('B'));
      await core.wait();
      await press(core, check('B'));
      spoken(core);
      await core.tester.ensureVisible(undo('B'));
      await core.wait();
      await press(core, undo('B'));
      expect(house.count('B', 'undo'), 1);
      const words = 'It is too late to undo that now.';
      expect(find.descendant(of: rowNote('B'), matching: find.text(words)), findsOneWidget);
      expect(find.text(words), findsOneWidget);
      expect(spoken(core).where((said) => said == words), hasLength(1));
      expect(linksIn(core.tester, byId('section.open')), ['A', 'C']);
      final at = core.tester.getTopLeft(rowNote('B')).dy;
      expect(at, greaterThan(core.tester.getTopLeft(check('A')).dy));
      expect(at, lessThan(core.tester.getTopLeft(check('C')).dy));
      // It is on the screen: the member is at the row.
      expect(core.tester.getRect(rowNote('B')).bottom, lessThanOrEqualTo(phone.height));
      expect(at, greaterThanOrEqualTo(0));
    });

    screenTest('of the last row of a section says so in its place', (core) async {
      final house = _House(core)..answer('P', 'undo', (_) => refusal(409, 'cannot_undo'));
      house.groups['any'] = ['P'];
      await home.openList(core, '/now', me: member());
      await core.tester.ensureVisible(check('P'));
      await core.wait();
      await press(core, check('P'));
      await core.tester.ensureVisible(undo('P'));
      await core.wait();
      await press(core, undo('P'));
      expect(find.descendant(of: byId('section.any'), matching: rowNote('P')), findsOneWidget);
    });

    screenTest('that comes after the member left and came back shows on the Now that is open', (core) async {
      final held = Held();
      _House(core).answer('B', 'discard', held.call);
      final router = await home.openList(core, '/now', me: member());
      await press(core, discard('B'));
      router.go('/house');
      await core.wait();
      router.go('/now');
      await core.wait();
      expect(linksIn(core.tester, byId('section.open')), ['A', 'C']);
      held.answer(refusal(429, 'too_many_requests'));
      await core.wait();
      expect(find.text('Server words.'), findsOneWidget);
      expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
    });
  });

  group('the focus', () {
    screenTest('goes to the title of the page when the section has gone with its last row', (core) async {
      _House(core).groups['open'] = ['A'];
      await home.openList(core, '/now', me: member());
      await press(core, check('A'));
      await core.wait(const Duration(seconds: 6));
      await core.wait(const Duration(seconds: 1));
      expect(byId('section.open'), findsNothing);
      expectFocus(core, byId('heading.page'));
    });

    screenTest('goes to the heading of Today, which stays when it is empty', (core) async {
      _House(core);
      await home.openList(core, '/now', me: member());
      await press(core, check('T'));
      await core.wait(const Duration(seconds: 6));
      await core.wait(const Duration(seconds: 1));
      expect(find.text('Nothing planned for today'), findsOneWidget);
      expectFocus(core, byId('heading.today'));
    });

    screenTest('stays with a member who has gone elsewhere', (core) async {
      _House(core);
      await home.openList(core, '/now', me: member());
      await press(core, discard('B'));
      for (var i = 0; i < 60 && !isFocused(core, check('P')); i++) {
        await tab(core.tester);
      }
      await core.wait(const Duration(seconds: 6));
      await core.wait(const Duration(seconds: 1));
      expect(linksIn(core.tester, byId('section.open')), ['A', 'C']);
      expectFocus(core, check('P'));
    });

    for (final part in ['check', 'discard']) {
      screenTest('follows a row to another section at the end of the day, on the same control ($part)', (core) async {
        final house = _House(core);
        await home.openList(core, '/now', me: member());
        final control = part == 'check' ? check('T') : discard('T');
        for (var i = 0; i < 40 && !isFocused(core, control); i++) {
          await tab(core.tester);
        }
        house.groups = {
          'today': [],
          'open': ['T', 'A', 'B', 'C'],
          'any': ['P'],
        };
        core.socket.say('tasks.changed');
        await core.wait();
        expect(linksIn(core.tester, byId('section.open')), ['T', 'A', 'B', 'C']);
        expectFocus(core, control);
      });
    }

    screenTest('is kept clear of the bar at the bottom of a phone', size: phone, (core) async {
      final house = _House(core);
      house.groups['open'] = ['A', 'B', 'C'];
      await home.openList(core, '/now', me: member());
      final bar = core.tester.getTopLeft(byId('link.nav.now')).dy;
      // The next row stands behind the bar when the one before it leaves.
      await core.tester.ensureVisible(discard('A'));
      await press(core, discard('A'));
      await core.wait(const Duration(seconds: 6));
      await core.wait(const Duration(seconds: 1));
      expectFocus(core, check('B'));
      expect(core.tester.getBottomLeft(check('B')).dy, lessThanOrEqualTo(bar));
    });

    screenTest('goes to the title of the page after "Try again" has worked', (core) async {
      final house = _House(core);
      core.server.handlers[_now] = (_) => refusal(503, 'unavailable');
      await home.openList(core, '/now', me: member());
      expect(byId('button.now.retry'), findsNothing);
      await core.wait(const Duration(seconds: 1));
      await core.wait(const Duration(seconds: 2));
      expect(core.server.count(_now), 3, reason: 'two more tries by itself');
      expect(find.text('Server words.'), findsOneWidget);
      core.server.handlers[_now] = (_) => json(200, house.now());
      await press(core, byId('button.now.retry'));
      expect(find.text('A'), findsOneWidget);
      expectFocus(core, byId('heading.page'));
    });
  });

  screenTest('Tab goes through the whole left column first, then the right one', (core) async {
    final house = _House(core);
    house.groups = {
      'today': ['T', 'A'],
      'open': ['B', 'C'],
      'any': ['P'],
    };
    await home.openList(core, '/now', me: member());
    final seen = <String>[];
    for (var i = 0; i < 40; i++) {
      await tab(core.tester);
      for (final name in ['T', 'A', 'B', 'C', 'P']) {
        if (isFocused(core, check(name))) seen.add(name);
      }
      if (seen.lastOrNull == 'P') break;
    }
    expect(seen, ['T', 'A', 'B', 'C', 'P']);
  });

  screenTest('with reduced motion there is no bar, and the row goes at once after 6 seconds', (core) async {
    core.tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(core.tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    _House(core);
    await home.openList(core, '/now', me: member());
    await press(core, check('B'));
    expect(find.byType(FractionallySizedBox), findsNothing);
    await core.wait(const Duration(milliseconds: 6001));
    expect(linksIn(core.tester, byId('section.open')), ['A', 'C']);
  });

  screenTest('a task saved for a later day is told once, until the next action', (core) async {
    _House(core);
    final router = await home.openList(core, '/now?who=none', me: member());
    BuildContext screen() => core.tester.element(find.byType(ShellPage));
    await press(core, byId('link.task.o-A'));
    expect(addressOf(router), '/tasks/t-A');
    returnFromEditor(screen(), EditorOrigin.of(router.state), savedFor: '2026-12-11');
    await core.wait();
    expect(addressOf(router), '/now?who=none');
    const line = 'Saved. It will show on Now on Friday 11 December 2026.';
    expect(find.text(line), findsOneWidget);
    await press(core, check('B'));
    expect(find.text(line), findsNothing);
    router.go('/house');
    await core.wait();
    router.go('/now');
    await core.wait();
    expect(find.text(line), findsNothing);
  });

  screenTest('another member starts with no row that waits, no note and nothing said', (core) async {
    final house = _House(core);
    await home.openList(core, '/now', me: member());
    await press(core, check('B'));
    house.gone.clear();
    spoken(core);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'ana'));
    core.session.refresh().ignore();
    await core.wait();
    await core.wait(const Duration(milliseconds: 50));
    expect(undo('B'), findsNothing);
    expect(linksIn(core.tester, byId('section.open')), ['A', 'B', 'C']);
    expect(spoken(core), isEmpty);
  });

  screenTest('long French words stay apart in a row that waits', size: phone, (core) async {
    _House(core, schedule: sent.afterCompletion(1, 'weeks')).next = '2027-01-04';
    await home.openList(core, '/now', me: member(language: 'fr'));
    await core.tester.ensureVisible(discard('A'));
    await core.wait();
    await press(core, discard('A'));
    await core.tester.ensureVisible(check('B'));
    await core.wait();
    await press(core, check('B'));
    expect(undo('B'), findsOneWidget);
    expectWordsApart(core.tester, within: byId('section.open'));
  });

  screenTest('the filter hides open rows, never one in its undo time, and shows everything again', (core) async {
    final server = core.server.handlers;
    Map<String, Object?> of(String title, String who, String room) => sent.entry(
      title,
      assignee: {...sent.member(title), 'id': who},
      places: [sent.place('Room', id: room)],
    );
    final cook = of('Cook', home.alex, home.kitchen);
    final sweep = of('Sweep', home.sam, home.garage);
    server
      ..[_now] = ((_) => json(200, sent.now(dueToday: [cook], stillOpen: [sweep])))
      ..[_House._post('Cook', 'complete')] = (_) {
        server[_now] = (_) => json(200, sent.now(stillOpen: [sweep]));
        return json(200, <String, Object?>{});
      };
    final router = await openApp(core, '/now', me: home.household(core));
    await press(core, check('Cook'));
    router.go('/now?who=me');
    await core.wait();
    expect(linksIn(core.tester, byId('section.today')), ['Cook']);
    expect(undo('Cook'), findsOneWidget);
    expect(linksIn(core.tester, byId('section.open')), ['Sweep']);

    await core.wait(const Duration(seconds: 6));
    await core.wait(const Duration(milliseconds: 300));
    // Nothing is hidden, so Today speaks in its ordinary words.
    expect(find.byType(EmptyByFilter), findsNothing);
    expect(find.byType(EmptyState), findsOneWidget);

    router.go('/now?room=${home.kitchen}');
    await core.wait();
    expect(byId('section.open'), findsNothing);
    expect(find.byType(EmptyByFilter), findsOneWidget);
    await press(core, byId('button.filters.show-everything'));
    expect(addressOf(router), '/now');
    expect(linksIn(core.tester, byId('section.open')), ['Sweep']);
  });
}
