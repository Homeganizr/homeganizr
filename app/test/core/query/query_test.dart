import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/household/today.dart';
import 'package:homeganizr/core/query/query.dart';
import 'package:homeganizr/core/query/query_hub.dart';

import '../support.dart';

const _now = 'GET /api/v1/now';
const _creation = 'GET /api/v1/household-creation';

// A feature writes `@riverpod` in place of these providers. A test has no generated code.

final keptProvider = NotifierProvider<Kept, Answer<Now>>(Kept.new);

class Kept extends Notifier<Answer<Now>> with Query<Now> {
  @override
  Answer<Now> build() => query(rereadOn: {LiveEvent.tasks});
  @override
  Future<Now> read(HomeganizrApi api, CancelToken cancel) => api.now.getNow(cancelToken: cancel);
}

final sentencesProvider = NotifierProvider<Sentences, Answer<Now>>(Sentences.new);

class Sentences extends Notifier<Answer<Now>> with Query<Now> {
  @override
  Answer<Now> build() => query(followsLanguage: true);
  @override
  Future<Now> read(HomeganizrApi api, CancelToken cancel) => api.now.getNow(cancelToken: cancel);
}

final publicProvider = NotifierProvider<Public, Answer<HouseholdCreation>>(Public.new);

class Public extends Notifier<Answer<HouseholdCreation>> with Query<HouseholdCreation> {
  @override
  Answer<HouseholdCreation> build() => query(needsSession: false);
  @override
  Future<HouseholdCreation> read(HomeganizrApi api, CancelToken cancel) =>
      api.session.getHouseholdCreation(cancelToken: cancel);
}

final turningProvider = NotifierProvider<Turning, Answer<Now>>(Turning.new);

class Turning extends Notifier<Answer<Now>> with Query<Now> {
  @override
  Answer<Now> build() => query(dayOf: (now) => now.today);
  @override
  Future<Now> read(HomeganizrApi api, CancelToken cancel) => api.now.getNow(cancelToken: cancel);
}

ResponseBody now(String today, {String? date}) =>
    json(200, {'today': today, 'due_today': <Object>[], 'still_open': <Object>[], 'any_time': <Object>[]}, date: date);

void main() {
  /// Signed in, with the first hello behind.
  Future<void> open(Core core) async {
    await core.open(me: member());
    core.socket.hello();
    await core.wait();
  }

  coreTest('the last answer stays while a new read is on its way, and goes on when it lands', (core) async {
    final held = Held();
    core.server.handlers[_now] = held.call;
    await open(core);
    final kept = core.show(keptProvider);
    expect((kept.read().data, kept.read().reading), (null, true));
    await core.wait();
    held.answer(now('2026-12-01'));
    await core.wait();
    expect((kept.read().data!.today, kept.read().reading), ('2026-12-01', false));
    core.socket.say('tasks.changed');
    expect((kept.read().data!.today, kept.read().reading), ('2026-12-01', true));
    await core.wait();
    held.answer(now('2026-12-02'));
    await core.wait();
    expect((kept.read().data!.today, kept.read().reading), ('2026-12-02', false));
  });

  for (final lateFirst in [true, false]) {
    coreTest('a read that starts after the event wins over the one on its way (${lateFirst ? 'late' : 'in order'})', (
      core,
    ) async {
      final held = Held();
      core.server.handlers[_now] = held.call;
      await open(core);
      final kept = core.show(keptProvider);
      await core.wait();
      core.socket.say('tasks.changed');
      await core.wait();
      final answers = [(0, now('2026-12-01')), (1, now('2026-12-02'))];
      for (final (index, body) in lateFirst ? answers.reversed : answers) {
        held.answerAt(index, body);
        await core.wait();
      }
      expect(kept.read().data!.today, '2026-12-02');
      expect(core.server.count(_now), 2);
    });
  }

  coreTest('an event that the query does not name changes nothing', (core) async {
    core.server.handlers[_now] = (_) => now('2026-12-01');
    await open(core);
    core.show(keptProvider);
    await core.wait();
    core.socket
      ..say('members.changed')
      ..say('items.changed');
    await core.wait();
    expect(core.server.count(_now), 1);
  });

  coreTest('off the screen it is only marked, and reads again when it is shown', (core) async {
    core.server.handlers[_now] = (_) => now('2026-12-01');
    await open(core);
    final kept = core.show(keptProvider);
    await core.wait();
    kept.close();
    core.socket
      ..say('tasks.changed')
      ..say('tasks.changed');
    await core.wait();
    expect(core.server.count(_now), 1);
    final again = core.show(keptProvider);
    expect(again.read().data!.today, '2026-12-01');
    await core.wait();
    expect(core.server.count(_now), 2);
  });

  coreTest('an event that comes off the screen gives up the read on its way', (core) async {
    final held = Held();
    core.server.handlers[_now] = held.call;
    await open(core);
    final kept = core.show(keptProvider);
    await core.wait();
    kept.close();
    core.socket.say('tasks.changed');
    held.answer(now('2026-12-01'));
    await core.wait();
    expect(core.container.read(keptProvider).data, isNull);
    final again = core.show(keptProvider);
    await core.wait();
    held.answer(now('2026-12-02'));
    await core.wait();
    expect(again.read().data!.today, '2026-12-02');
  });

  coreTest('a second widget that shows it sends nothing', (core) async {
    core.server.handlers[_now] = (_) => now('2026-12-01');
    await open(core);
    core.show(keptProvider);
    await core.wait();
    core.show(keptProvider);
    await core.wait();
    expect(core.server.count(_now), 1);
  });

  testWidgets('a screen under another one does not read, and catches up when it is back', (tester) async {
    final core = Core(tester);
    core.server.handlers[_now] = (_) => now('2026-12-01');
    await open(core);
    Widget app({required bool shown}) => UncontrolledProviderScope(
      container: core.container,
      child: TickerMode(
        enabled: shown,
        child: Consumer(
          builder: (context, ref, _) {
            ref.watch(keptProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpWidget(app(shown: true));
    await core.wait();
    expect(core.server.count(_now), 1);
    await tester.pumpWidget(app(shown: false));
    core.socket.say('tasks.changed');
    await core.wait();
    expect(core.server.count(_now), 1);
    await tester.pumpWidget(app(shown: true));
    await core.wait();
    expect(core.server.count(_now), 2);
    await tester.pumpWidget(const SizedBox());
    core.container.dispose();
  });

  group('the session', () {
    coreTest('drops the answer at its end, on screen or not, and reads nothing until the next one', (core) async {
      core.server.handlers[_now] = (_) => now('2026-12-01');
      core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(id: 'alex'));
      await open(core);
      final kept = core.show(keptProvider);
      final hidden = core.show(sentencesProvider);
      await core.wait();
      await core.done(core.session.signOut());
      expect(kept.read().data, isNull);
      expect(hidden.read().data, isNull);
      await core.wait(const Duration(minutes: 5));
      expect(core.server.count(_now), 2);
      core.server.handlers[_now] = (_) => now('2026-12-09');
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      expect(kept.read().data!.today, '2026-12-09');
    });

    coreTest('an answer of an ended session never lands in the next one', (core) async {
      final held = Held();
      core.server.handlers[_now] = held.call;
      core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(id: 'alex'));
      await open(core);
      final kept = core.show(keptProvider);
      await core.wait();
      await core.done(core.session.signOut());
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      await core.wait();
      held.answer(now('2026-12-01'));
      await core.wait();
      expect(kept.read().data, isNull);
      held.answer(now('2026-12-02'));
      await core.wait();
      expect(kept.read().data!.today, '2026-12-02');
    });

    coreTest('is not needed for what anybody may read, and does not take it away', (core) async {
      core.server.handlers[_creation] = (_) => json(200, {'open': true});
      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
      await core.open();
      final public = core.show(publicProvider);
      await core.wait();
      expect(public.read().data, isNotNull);
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      expect(public.read().data, isNotNull);
      expect(core.server.count(_creation), 1);
    });
  });

  group('a read that fails', () {
    coreTest('is tried twice more, and then says so and keeps the last answer', (core) async {
      core.server.handlers[_now] = (_) => now('2026-12-01');
      await open(core);
      final kept = core.show(keptProvider);
      await core.wait();
      core.server.handlers[_now] = (_) => json(503, {'code': 'unavailable', 'message': 'In a moment.'});
      core.socket.say('tasks.changed');
      await core.wait();
      expect((kept.read().failure, kept.read().reading), (null, true));
      await core.wait(const Duration(seconds: 1));
      expect(core.server.count(_now), 3);
      await core.wait(const Duration(seconds: 2));
      expect(core.server.count(_now), 4);
      await core.wait(const Duration(minutes: 5));
      expect(core.server.count(_now), 4);
      final answer = kept.read();
      expect(answer.data!.today, '2026-12-01');
      expect(errorView(answer, const Locale('en')), (words: 'In a moment.', retrying: false));
    });

    coreTest('with a refusal is not tried again by itself', (core) async {
      core.server.handlers[_now] = (_) => refusal(404, 'not_found');
      await open(core);
      core.show(keptProvider);
      await core.wait(const Duration(minutes: 5));
      expect(core.server.count(_now), 1);
    });

    coreTest('keeps its view while "Try again" is on its way, and two presses send one request', (core) async {
      core.server.handlers[_now] = (_) => refusal(404, 'not_found');
      await open(core);
      final kept = core.show(keptProvider);
      await core.wait();
      final held = Held();
      core.server.handlers[_now] = held.call;
      core.container.read(keptProvider.notifier)
        ..tryAgain()
        ..tryAgain();
      await core.wait();
      expect(core.server.count(_now), 2);
      expect(errorView(kept.read(), const Locale('en')), (words: 'Server words.', retrying: true));
      held.answer(now('2026-12-01'));
      await core.wait();
      expect(errorView(kept.read(), const Locale('en')), isNull);
    });
  });

  test('the error view', () {
    const en = Locale('en');
    expect(errorView(const Answer<String>(reading: true), en), isNull);
    expect(errorView(const Answer<String>(data: 'x'), en), isNull);
    final failure = Exception('no words for the person');
    expect(errorView(Answer<String>(data: 'x', failure: failure, failedIn: en), en), (words: null, retrying: false));
  });

  coreTest("the server's words go when the language changes", (core) async {
    core.server.handlers[_now] = (_) => refusal(404, 'not_found');
    await open(core);
    final kept = core.show(keptProvider);
    await core.wait();
    expect(errorView(kept.read(), const Locale('fr')), (words: null, retrying: false));
  });

  coreTest('a new language or time format reads again only what holds sentences of the server', (core) async {
    core.server.handlers[_now] = (_) => now('2026-12-01');
    await open(core);
    core.show(keptProvider);
    core.show(sentencesProvider);
    await core.wait();
    expect(core.server.count(_now), 2);
    core.socket.say('me.updated', {'me': member(version: 2, language: 'fr')});
    await core.wait();
    expect(core.server.count(_now), 3);
    expect(core.server.sent.last.headers['Accept-Language'], 'fr');
    core.socket.say('me.updated', {'me': member(version: 3, language: 'fr', timeFormat: 'h24')});
    await core.wait();
    expect(core.server.count(_now), 4);
  });

  coreTest('an answer says whether its read started before a write was answered', (core) async {
    core.server.handlers[_now] = (_) => now('2026-12-01');
    await open(core);
    final kept = core.show(keptProvider);
    await core.wait();
    final after = core.container.read(queryHubProvider).lastRead;
    expect(kept.read().readNumber, lessThanOrEqualTo(after));
    core.container.read(keptProvider.notifier).reread();
    await core.wait();
    expect(kept.read().readNumber, greaterThan(after));
  });

  coreTest('an answer that a write brings is shown at once, and a read on its way does not replace it', (core) async {
    final held = Held();
    core.server.handlers[_now] = held.call;
    await open(core);
    final kept = core.show(keptProvider);
    await core.wait();
    final notifier = core.container.read(keptProvider.notifier);
    notifier.put(const Now(today: '2026-12-05', dueToday: [], stillOpen: [], anyTime: []), then: false);
    held.answer(now('2026-12-01'));
    await core.wait();
    expect(kept.read().data!.today, '2026-12-05');
    expect(core.server.count(_now), 1);
  });

  coreTest('nor does another try of a read that failed before the write', (core) async {
    core.server.handlers[_now] = (_) => refusal(500, 'internal');
    await open(core);
    final kept = core.show(keptProvider);
    await core.wait();
    core.server.handlers[_now] = (_) => now('2026-12-01');
    core.container
        .read(keptProvider.notifier)
        .put(const Now(today: '2026-12-05', dueToday: [], stillOpen: [], anyTime: []), then: false);
    await core.wait(const Duration(seconds: 10));
    expect((kept.read().data!.today, kept.read().failure), ('2026-12-05', null));
    expect(core.server.count(_now), 1);
  });

  group("the household's day", () {
    const zone = Duration(hours: 1);
    final overrides = [zoneOffsetOverride(zone)];

    /// Starts one minute before the household's midnight, by the server's clock.
    Future<void> openLate(Core core) async {
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(), date: 'Wed, 02 Dec 2026 22:59:00 GMT');
      await open(core);
    }

    coreTest('turns by the clock of the server, and the list that shows it reads again', (core) async {
      core.server.handlers[_now] = (_) => now('2026-12-02');
      await openLate(core);
      core.show(turningProvider);
      final day = core.show(householdDayProvider);
      await core.wait();
      expect((day.read(), core.server.count(_now)), ('2026-12-02', 1));
      core.server.handlers[_now] = (_) => now('2026-12-03');
      await core.wait(const Duration(seconds: 61));
      expect((day.read(), core.server.count(_now)), ('2026-12-03', 2));
      await core.wait(const Duration(minutes: 30));
      expect(core.server.count(_now), 2);
    }, overrides: overrides);

    coreTest('is asked for four times more while the server is behind, and then at the next midnight', (core) async {
      core.server.handlers[_now] = (_) => now('2026-12-02');
      await openLate(core);
      final turning = core.show(turningProvider);
      await core.wait(const Duration(seconds: 61));
      expect(core.server.count(_now), 2);
      for (final (index, pause) in Query.dayPauses.indexed) {
        await core.wait(pause);
        expect(core.server.count(_now), 3 + index);
      }
      await core.wait(const Duration(hours: 20));
      expect(core.server.count(_now), 6);
      core.server.handlers[_now] = (_) => now('2026-12-04');
      await core.wait(const Duration(hours: 4));
      expect(core.server.count(_now), 7);
      expect(turning.read().data!.today, '2026-12-04');
    }, overrides: overrides);

    coreTest('a failed read at midnight is made up for', (core) async {
      core.server.handlers[_now] = (_) => now('2026-12-02');
      await openLate(core);
      final turning = core.show(turningProvider);
      await core.wait();
      core.server.handlers[_now] = (_) => refusal(400, 'no');
      await core.wait(const Duration(seconds: 61));
      core.server.handlers[_now] = (_) => now('2026-12-03');
      await core.wait(const Duration(seconds: 15));
      expect(turning.read().data!.today, '2026-12-03');
    }, overrides: overrides);

    coreTest('that the device cannot tell is asked for every minute', (core) async {
      core.server.handlers[_now] = (_) => now('2026-12-02');
      await open(core);
      core.show(turningProvider);
      await core.wait();
      await core.wait(const Duration(minutes: 1));
      await core.wait(const Duration(minutes: 1));
      expect(core.server.count(_now), 3);
      expect(core.container.read(householdDayProvider), isNull);
    });
  });

  coreTest('put stores nothing when nobody is signed in, except for what anybody may read', (core) async {
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    await open(core);
    final kept = core.show(keptProvider);
    final public = core.show(publicProvider);
    await core.done(core.session.signOut());
    core.container
        .read(keptProvider.notifier)
        .put(const Now(today: '2026-12-05', dueToday: [], stillOpen: [], anyTime: []));
    core.container.read(publicProvider.notifier).put(const HouseholdCreation(open: true), then: false);
    expect(kept.read().data, isNull);
    expect(public.read().data?.open, isTrue);
  });
}
