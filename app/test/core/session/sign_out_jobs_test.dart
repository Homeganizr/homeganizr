import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/lasting.dart';
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/session/before_sign_out.dart';
import 'package:homeganizr/core/session/not_saved.dart';
import 'package:homeganizr/core/session/session.dart';

import '../support.dart';

const _signOut = 'DELETE /api/v1/session';

class _Job extends BeforeSignOut {
  _Job(this.kind, {this.stops = false});

  @override
  final NotSaved? kind;
  final bool stops;
  Completer<bool>? flying;
  bool waits = false;
  int sent = 0;
  @override
  bool lost = false;

  /// The member adds something.
  void press() => waits = true;

  void answer({bool saved = true}) {
    final flying = this.flying!;
    this.flying = null;
    flying.complete(saved);
  }

  @override
  Future<bool>? send() {
    if (waits) {
      waits = false;
      sent += 1;
      flying ??= Completer();
    }
    return flying?.future;
  }

  @override
  bool stop() {
    if (!stops || flying == null) return false;
    answer(saved: false);
    return true;
  }
}

void main() {
  const second = Duration(seconds: 1);
  Set<NotSaved> notSaved(Core core) => core.container.read(notSavedProvider);

  _Job job(Core core, {NotSaved? kind = NotSaved.count, bool stops = false}) {
    final job = _Job(kind, stops: stops)..press();
    core.container.read(signOutJobsProvider).add(job);
    return job;
  }

  Future<void> open(Core core) async {
    core.server.handlers[_signOut] = (_) => noContent();
    await core.open(me: member());
  }

  void hide(Core core) {
    core.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    core.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    addTearDown(() {
      core.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      core.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  }

  coreTest('the request waits for a job, and goes as soon as it is done', (core) async {
    await open(core);
    final counts = job(core);
    final leaving = core.session.signOut();
    expect(counts.sent, 1);
    await core.wait(second);
    expect(core.server.count(_signOut), 0);
    counts.answer();
    await core.done(leaving);
    expect(core.server.count(_signOut), 1);
    expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isTrue));
    expect(notSaved(core), isEmpty);
  });

  coreTest('a job that never ends holds the request for 3 seconds, and is possibly not saved', (core) async {
    await open(core);
    job(core);
    final leaving = core.session.signOut();
    await core.wait(const Duration(milliseconds: 2900));
    expect(core.server.count(_signOut), 0);
    await core.wait(const Duration(milliseconds: 100));
    await core.done(leaving);
    expect(core.server.count(_signOut), 1);
    expect(notSaved(core), {NotSaved.count});
  });

  coreTest('a job without a kind is sent and waited for, and nothing is said of it', (core) async {
    await open(core);
    final order = job(core, kind: null)..lost = true;
    final leaving = core.session.signOut();
    expect(order.sent, 1);
    await core.wait(const Duration(milliseconds: 2900));
    expect(core.server.count(_signOut), 0);
    await core.wait(const Duration(milliseconds: 100));
    await core.done(leaving);
    expect(core.server.count(_signOut), 1);
    expect(notSaved(core), isEmpty);
  });

  coreTest('what a job adds during the wait is waited for, within the same 3 seconds', (core) async {
    await open(core);
    final counts = job(core);
    final leaving = core.session.signOut();
    await core.wait(second);
    counts
      ..answer()
      ..press();
    await core.wait(second);
    expect(counts.sent, 2);
    expect(core.server.count(_signOut), 0);
    await core.wait(second);
    await core.done(leaving);
    expect(core.server.count(_signOut), 1);
    expect(notSaved(core), {NotSaved.count});
  });

  coreTest('a job can be stopped after the wait and before the request', (core) async {
    await open(core);
    final pictures = job(core, kind: NotSaved.picture, stops: true);
    var flyingAtRequest = true;
    core.server.handlers[_signOut] = (_) {
      flyingAtRequest = pictures.flying != null;
      return noContent();
    };
    final leaving = core.session.signOut();
    await core.wait(const Duration(seconds: 3));
    await core.done(leaving);
    expect(flyingAtRequest, isFalse);
    expect(notSaved(core), {NotSaved.picture});
  });

  coreTest('a loss that the member was not told of counts, and so does a refused job', (core) async {
    await open(core);
    core.container.read(signOutJobsProvider).add(_Job(NotSaved.count)..lost = true);
    final pictures = job(core, kind: NotSaved.picture);
    final leaving = core.session.signOut();
    pictures.answer(saved: false);
    await core.done(leaving);
    expect(notSaved(core), {NotSaved.count, NotSaved.picture});
  });

  coreTest('the window closes during the wait: exactly one request goes, in that moment', (core) async {
    final held = Held();
    await open(core);
    core.server.handlers[_signOut] = held.call;
    job(core);
    final leaving = core.session.signOut();
    await core.wait(second);
    expect(core.server.count(_signOut), 0);
    hide(core);
    // No pump and no await between: a page that closes runs no timer any more.
    expect(core.server.count(_signOut), 1);
    expect(core.server.sent.last.extra[lastsBeyondPage], isTrue);
    await core.wait(const Duration(seconds: 3));
    held.answer(noContent());
    await core.done(leaving);
    expect(core.server.count(_signOut), 1);
    expect(core.state, isA<SignedOut>());
    expect(notSaved(core), {NotSaved.count});
  });

  coreTest('two presses during the wait send one request', (core) async {
    await open(core);
    final counts = job(core);
    final both = [core.session.signOut(), core.session.signOut()];
    await core.wait();
    counts.answer();
    await core.done(Future.wait(both));
    expect(counts.sent, 1);
    expect(core.server.count(_signOut), 1);
  });

  coreTest('a sign-out that fails leaves no line, and the next press sends again', (core) async {
    await open(core);
    core.server.handlers.remove(_signOut);
    final counts = job(core);
    final leaving = core.session.signOut();
    counts.answer(saved: false);
    expect(await core.failureOf(leaving), isA<NoAnswer>());
    expect(core.state, isA<SignedIn>());
    expect(notSaved(core), isEmpty);
    core.server.handlers[_signOut] = (_) => noContent();
    await core.done(core.session.signOut());
    expect(core.state, isA<SignedOut>());
  });

  coreTest('the session ends during the wait: no request, and a new session is not ended', (core) async {
    await open(core);
    job(core);
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(id: 'alex'));
    final leaving = core.session.signOut();
    await core.wait(second);
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.done(leaving);
    expect(notSaved(core), {NotSaved.count});
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    await core.wait(const Duration(seconds: 5));
    expect(core.server.count(_signOut), 0);
    expect(core.state.me!.member.id, 'alex');
    expect(notSaved(core), isEmpty);
  });

  coreTest('another member who took over the browser is told nothing', (core) async {
    await open(core);
    final pictures = job(core, kind: NotSaved.picture, stops: true);
    unawaited(pictures.send());
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member(id: 'alex'));
    core.socket.say('session.ended');
    await core.wait();
    expect(pictures.flying, isNull);
    expect(core.state, isA<SignedOut>());
    expect(notSaved(core), isEmpty);
  });
}
