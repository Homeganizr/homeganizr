import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/api.dart';
import '../api/gen/homeganizr_api.dart';
import '../device/server_clock.dart';
import '../session/session.dart';
import 'server_feature.dart';
import 'server_origin.dart';

part 'server_health.g.dart';

/// What the server says about itself: which versions of the app it works with, and whether it is a demo. Null until it
/// has answered, and when it does not.
///
/// It is asked once at the start and once after each change of server. A demo is asked again when the time has passed at
/// which it puts everything back, and after a session that ended by itself, which such a reset does too. When a later
/// question fails, the last answer stays. Every server is also asked again when the live connection names another
/// version than the last answer: it was upgraded meanwhile. A server that is too old for the app has no live connection,
/// so it is asked again when the app comes to the front, and with [askAgain].
@Riverpod(keepAlive: true)
class ServerHealth extends _$ServerHealth {
  /// How long after the time of its reset a demo is asked for the next one, so that it has put everything back.
  static const settling = Duration(seconds: 2);

  /// How long to wait when a demo still names a time that has passed, or did not answer.
  static const patience = Duration(minutes: 1);

  /// A timer stops while the device sleeps, and a browser cannot wait for weeks.
  static const _longest = Duration(hours: 1);

  Timer? _next;
  CancelToken? _asking;

  /// Ends when the question on its way is answered or has failed.
  Future<void>? _question;

  /// The version of the last `hello`, until it is compared with the answer.
  String? _heard;

  @override
  Health? build() {
    final origin = ref.watch(serverOriginProvider);
    _next = null;
    _asking = null;
    _question = null;
    _heard = null;
    if (origin == null) return null;
    ref.listen(sessionProvider, (before, now) {
      if (before is SignedIn && now is SignedOut && !now.onPurpose) unawaited(_ask());
    });
    // A turn later: on a phone, the clock is only set right while the others are told (`liveUpdates`).
    final window = AppLifecycleListener(onShow: () => scheduleMicrotask(_askIfDue));
    ref.onDispose(() {
      window.dispose();
      _next?.cancel();
      _asking?.cancel();
    });
    scheduleMicrotask(() => unawaited(_ask()));
    return null;
  }

  /// Asks, or waits with the question that is on its way: there is one at a time.
  Future<void> _ask() => ref.mounted ? _question ??= _send() : Future.value();

  Future<void> _send() async {
    final asking = _asking = CancelToken();
    Health? answer;
    try {
      answer = await ref.read(apiProvider).system.getHealth(cancelToken: asking);
    } on Object {
      // The server is away, or it is no server of ours. The session says so.
    }
    // The app went to another server meanwhile.
    if (!ref.mounted || !identical(_asking, asking)) return;
    _asking = null;
    _question = null;
    if (answer != null) state = answer;
    _plan();
    _askIfOther();
  }

  /// "Try again", on the screen for a server that is too old. It ends when the question is answered or has failed, also
  /// when that question was on its way already. A connection can die without a word, so a question without an answer is
  /// given up after as long as a sign-out. When that one was older than the press, a new one is then asked.
  Future<void> askAgain() async {
    final isOlder = _asking != null;
    final question = _ask();
    final asking = _asking;
    final timer = Timer(Session.patience, () => asking?.cancel());
    try {
      await question;
    } finally {
      timer.cancel();
    }
    if (isOlder && asking!.isCancelled && ref.mounted) await askAgain();
  }

  /// The live connection calls this with the version that each `hello` names.
  void heard(String version) {
    _heard = version;
    _askIfOther();
  }

  /// One `hello` leads to one question at most, also when the answer names yet another version. While a question is on
  /// its way, its answer is waited for: it can be older than the `hello`.
  void _askIfOther() {
    final heard = _heard;
    if (heard == null || _asking != null) return;
    _heard = null;
    if (heard != state?.version) unawaited(_ask());
  }

  void _askIfDue() {
    if (!ref.mounted) return;
    if (ref.read(serverTooOldProvider) != null) {
      unawaited(_ask());
      return;
    }
    final demo = state?.demo;
    if (demo == null) return;
    _left(demo) > Duration.zero ? _plan() : unawaited(_ask());
  }

  void _plan() {
    _next?.cancel();
    final demo = state?.demo;
    if (demo == null) return;
    final left = _left(demo);
    final wait = left <= Duration.zero ? patience : left + settling;
    _next = Timer(wait < _longest ? wait : _longest, _askIfDue);
  }

  Duration _left(Demo demo) => demo.resetsAt.difference(ref.read(serverClockProvider).now());
}

/// Not null when the server is a demo: its household is made up, it sends no email, and at `resetsAt` everything goes
/// back to how it began. Null for every other server, and while the app does not know.
@Riverpod(keepAlive: true)
Demo? demo(Ref ref) => ref.watch(serverHealthProvider.select((health) => health?.demo));

/// Whether many people share the server's one account. It then refuses what would shut the others out (the operations
/// marked `x-public-demo: refused` in the contract), so the app explains that in the place of the form or the key:
/// `DemoNote`.
@Riverpod(keepAlive: true)
bool isPublicDemo(Ref ref) => ref.watch(demoProvider)?.kind == DemoKind.demoPublic;
