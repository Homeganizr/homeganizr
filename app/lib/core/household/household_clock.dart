import '../device/device.dart';
import '../format/days.dart';

/// The days of a household, in its own time zone, wherever the device is.
class HouseholdClock {
  HouseholdClock(this.timeZone, this._offsetOf);

  final String timeZone;
  final ZoneOffset _offsetOf;

  /// The household's day at the moment [now], as the server writes a day. Null when the device does not know the zone.
  String? dayAt(DateTime now) {
    final offset = _offsetOf(timeZone, now);
    return offset == null ? null : dayOfUtc(now.toUtc().add(offset));
  }

  /// When the household's next day starts: its midnight, or the moment at which a clock change skips over midnight.
  DateTime? nextDayAfter(DateTime now) {
    final offset = _offsetOf(timeZone, now);
    if (offset == null) return null;
    final wall = now.toUtc().add(offset);
    final wallMidnight = DateTime.utc(wall.year, wall.month, wall.day + 1);
    final midnight = wallMidnight.subtract(offset);
    if (_offsetOf(timeZone, midnight) == offset) return midnight;

    // The clocks change before that midnight. Find the second at which they do: no zone changes twice in one day. A
    // change that comes after the first midnight, as when the clocks go back over it, was answered above.
    var before = now.millisecondsSinceEpoch;
    var after = midnight.millisecondsSinceEpoch;
    while (after - before > 1) {
      final middle = (before + after) ~/ 2;
      if (_offsetOf(timeZone, _utc(middle)) == offset) {
        before = middle;
      } else {
        after = middle;
      }
    }
    final change = _utc(after);
    final changed = wallMidnight.subtract(_offsetOf(timeZone, change) ?? offset);
    return changed.isAfter(change) ? changed : change;
  }

  static DateTime _utc(int milliseconds) => DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
}
