import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/server/server_health.dart';
import 'package:homeganizr/core/server/server_record.dart';
import 'package:homeganizr/core/session/session.dart';

import '../../features/demo.dart';
import '../support.dart';
import 'fake_vault.dart';

void main() {
  Demo? demoOf(Core core) => core.container.read(demoProvider);

  /// The app has read what the server says about itself, with a member signed in or nobody.
  Future<void> start(Core core, {bool signedIn = false}) async {
    core.show(serverHealthProvider);
    await core.open(me: signedIn ? member() : null);
  }

  DateTime inTime(Core core, Duration wait) => core.time.now().add(wait);

  for (final (kind, isDemo, isPublic) in [(null, false, false), ('store', true, false), ('public', true, true)]) {
    coreTest('one question tells that the server is ${kind ?? 'no demo'}', (core) async {
      onDemo(core, kind);
      await start(core);
      expect(demoOf(core) != null, isDemo);
      expect(core.container.read(isPublicDemoProvider), isPublic);
      expect(demoOf(core)?.signIn?.email, isPublic ? demoEmail : null);
      if (!isDemo) await core.wait(const Duration(days: 2));
      expect(core.server.count(health), 1);
    });
  }

  coreTest('a kind that this build does not know is a demo, and not a public one', (core) async {
    core.server.handlers[health] = (_) => json(200, {
      ...healthOf(null),
      'demo': {'kind': 'later', 'resets_at': '2099-01-01T00:00:00Z'},
    });
    await start(core);
    expect(demoOf(core), isNotNull);
    expect(core.container.read(isPublicDemoProvider), isFalse);
  });

  coreTest('a failed read is silent and is not repeated', (core) async {
    core.server.handlers[health] = (_) => json(503, null);
    await start(core);
    await core.wait(const Duration(days: 1));
    expect(demoOf(core), isNull);
    expect(core.server.count(health), 1);
  });

  coreTest('it is asked again when everything was put back, also hours later', (core) async {
    onDemo(core, 'public', resets: inTime(core, const Duration(hours: 5)));
    await start(core);
    final next = inTime(core, const Duration(hours: 29));
    onDemo(core, 'public', resets: next);
    for (var hour = 0; hour < 5; hour++) {
      expect(core.server.count(health), 1);
      await core.wait(const Duration(hours: 1));
    }
    await core.wait(ServerHealth.settling);
    expect(core.server.count(health), 2);
    expect(demoOf(core)?.resetsAt, next.toUtc());
  });

  coreTest('while the server still names the old time or does not answer, it is asked once a minute', (core) async {
    onDemo(core, 'store', resets: inTime(core, const Duration(minutes: 10)));
    await start(core);
    await core.wait(const Duration(minutes: 10) + ServerHealth.settling);
    expect(core.server.count(health), 2);
    core.server.handlers[health] = (_) => json(503, null);
    await core.wait(ServerHealth.patience);
    expect(core.server.count(health), 3);
    expect(demoOf(core), isNotNull, reason: 'the last answer stays');
    onDemo(core, 'store', resets: inTime(core, const Duration(days: 1)));
    await core.wait(ServerHealth.patience);
    expect(core.server.count(health), 4);
    await core.wait(const Duration(minutes: 30));
    expect(core.server.count(health), 4);
  });

  coreTest('a window that comes back asks when the time has passed meanwhile, and not before', (core) async {
    void go(List<AppLifecycleState> states) => states.forEach(core.tester.binding.handleAppLifecycleStateChanged);
    Future<void> sleep(Duration duration) async {
      go([AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
      core.sleep(duration);
      go([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await core.wait();
    }

    onDemo(core, 'public', resets: inTime(core, const Duration(hours: 3)));
    await start(core);
    // The device's clock is all there is: the fake server names no time.
    await sleep(const Duration(hours: 1));
    expect(core.server.count(health), 1);
    onDemo(core, 'public');
    await sleep(const Duration(hours: 3));
    expect(core.server.count(health), 2);
  });

  coreTest('a session that ended by itself asks again', (core) async {
    onDemo(core, 'public');
    await start(core, signedIn: true);
    onDemo(core, null);
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.wait();
    expect(core.state, isA<SignedOut>());
    expect(core.server.count(health), 2);
    expect(demoOf(core), isNull);
  });

  coreTest('"Sign out" does not', (core) async {
    onDemo(core, 'public');
    await start(core, signedIn: true);
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    await core.done(core.session.signOut());
    expect(core.state, isA<SignedOut>());
    expect(core.server.count(health), 1);
  });

  group('the version that the live connection names', () {
    void say(Core core, String version) =>
        core.server.handlers[health] = (_) => json(200, healthOf(null, version: version));
    String? versionOf(Core core) => core.container.read(serverHealthProvider)?.version;

    coreTest('asks nothing when it is the known one, and once when it is another', (core) async {
      say(core, '0.0.9');
      await start(core, signedIn: true);
      core.socket.hello('0.0.9');
      await core.wait();
      expect(core.server.count(health), 1);
      say(core, '0.0.10');
      core.socket.hello('0.0.10');
      await core.wait();
      expect(core.server.count(health), 2);
      expect(versionOf(core), '0.0.10');
      core.socket.hello('0.0.10');
      await core.wait();
      expect(core.server.count(health), 2);
    });

    coreTest('leads to one question only, when the answer does not agree', (core) async {
      say(core, '0.0.9');
      await start(core, signedIn: true);
      core.socket.hello('0.0.10');
      await core.wait(const Duration(hours: 1));
      expect(core.server.count(health), 2);
      expect(versionOf(core), '0.0.9');
    });

    coreTest('keeps the last answer when the question fails', (core) async {
      say(core, '0.0.9');
      await start(core, signedIn: true);
      core.server.handlers[health] = (_) => json(503, null);
      core.socket.hello('0.0.10');
      await core.wait();
      expect(core.server.count(health), 2);
      expect(versionOf(core), '0.0.9');
    });

    coreTest('waits for a question on its way, whose answer can be older', (core) async {
      final held = Held();
      core.server.handlers[health] = held.call;
      await start(core, signedIn: true);
      core.socket.hello('0.0.10');
      await core.wait();
      expect(held.waiting, 1);
      held.answer(json(200, healthOf(null, version: '0.0.9')));
      await core.wait();
      expect(held.waiting, 1);
      held.answer(json(200, healthOf(null, version: '0.0.10')));
      await core.wait();
      expect((held.waiting, versionOf(core)), (0, '0.0.10'));
    });
  });

  late ServerRecord record;
  coreTest('another server is asked for itself, and a late answer of the one before changes nothing', (core) async {
    final late = Held();
    core.server.handlers[health] = late.call;
    await start(core);
    onDemo(core, null);
    record.moveTo('https://other.example');
    await core.wait();
    expect(core.server.count(health), 2);
    late.answer(json(200, healthOf('public')));
    await core.wait();
    expect(demoOf(core), isNull);
  }, record: () => record = ServerRecord(FakeVault())..moveTo(homeOrigin));
}
