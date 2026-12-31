import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/api.dart';
import '../api/gen/homeganizr_api.dart';
import '../device/server_clock.dart';
import '../session/session.dart';
import 'server_origin.dart';

part 'server_health.g.dart';

/// What the server says about itself: which versions of the app it works with, and whether it is a demo. Null until it
/// has answered, and when it does not.
///
/// It is asked once at the start and once after each change of server. A demo is asked again when the time has passed at
/// which it puts everything back, and after a session that ended by itself, which such a reset does too. When a later
/// question fails, the last answer stays.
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

  @override
  Health? build() {
    final origin = ref.watch(serverOriginProvider);
    _next = null;
    _asking = null;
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

  Future<void> _ask() async {
    if (!ref.mounted || _asking != null) return;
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
    if (answer != null) state = answer;
    _plan();
  }

  void _askIfDue() {
    if (!ref.mounted) return;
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
