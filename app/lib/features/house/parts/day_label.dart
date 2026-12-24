import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/device/device.dart';
import '../../../core/device/server_clock.dart';
import '../../../core/format/format.dart';
import '../../../core/household/household_clock.dart';
import '../../../core/household/today.dart';
import '../../../core/session/session.dart';

part 'day_label.g.dart';

/// Writes a moment that the server sent as a day of the household's calendar, in the member's language. The year shows
/// only when it is not this one. Where the device does not know the household's time zone, it is the device's own day.
///
/// ```dart
/// final day = ref.watch(dayLabelProvider);
/// day.short(token.expiresAt); // "Sat 12 Dec"
/// ```
class DayLabel {
  const DayLabel._(this._format, this._clock, this._today);

  final Format _format;
  final HouseholdClock? _clock;
  final String _today;

  /// The household's day of [moment], as the server writes a day.
  String dayOf(DateTime moment) => _clock?.dayAt(moment) ?? dayOnDevice(moment);

  /// "Sat 12 Dec"
  String short(DateTime moment) => _format.shortDay(dayOf(moment), today: _today);

  /// "12 December"
  String dayMonth(DateTime moment) => _format.dayMonth(dayOf(moment), today: _today);

  /// The same [day], which never comes apart at the end of a line ("12" alone, then "December").
  static String together(String day) => day.replaceAll(' ', '\u00a0');

  /// "Saturday 12 December 2026"
  String long(DateTime moment) => _format.longDay(dayOf(moment));
}

@riverpod
DayLabel dayLabel(Ref ref) {
  final timeZone = ref.watch(sessionProvider.select((session) => session.me?.household.timeZone));
  final clock = timeZone == null ? null : HouseholdClock(timeZone, ref.watch(zoneOffsetProvider));
  final now = ref.watch(serverClockProvider).now();
  final today = ref.watch(householdDayProvider) ?? clock?.dayAt(now) ?? dayOnDevice(now);
  return DayLabel._(ref.watch(formatProvider), clock, today);
}
