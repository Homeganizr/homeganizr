import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/device.dart';
import '../device/server_clock.dart';
import '../session/session.dart';
import 'household_clock.dart';

part 'today.g.dart';

/// Today in the household, as the server writes a day (`2026-12-05`). It changes by itself when the household's day
/// turns, by the server's clock.
///
/// Null when nobody is signed in, and when the device does not know the household's time zone. Then use the day in the
/// server's answer.
@Riverpod(keepAlive: true)
class HouseholdDay extends _$HouseholdDay {
  Timer? _turn;

  @override
  String? build() {
    ref.onDispose(() => _turn?.cancel());
    final timeZone = ref.watch(sessionProvider.select((session) => session.me?.household.timeZone));
    if (timeZone == null) return null;
    final clock = HouseholdClock(timeZone, ref.watch(zoneOffsetProvider));
    final server = ref.watch(serverClockProvider);
    // At most an hour: a timer stops while the device sleeps.
    const longest = Duration(hours: 1);
    void wait() {
      _turn?.cancel();
      final now = server.now();
      final next = clock.nextDayAfter(now);
      if (next == null) return;
      final left = next.difference(now) + const Duration(milliseconds: 1);
      _turn = Timer(left < longest ? left : longest, () => server.onHeard?.call());
    }

    server.onHeard = () {
      final day = clock.dayAt(server.now());
      if (day != state) state = day;
      wait();
    };
    ref.onDispose(() => server.onHeard = null);
    wait();
    return clock.dayAt(server.now());
  }
}
