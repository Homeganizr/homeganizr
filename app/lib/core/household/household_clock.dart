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

    // The clocks change before that midnight.
    final change = _changeBetween(now, midnight, offset);
    final changed = wallMidnight.subtract(_offsetOf(timeZone, change) ?? offset);
    return changed.isAfter(change) ? changed : change;
  }

  /// The moment of a [time] (`20:00`) on a [day], as the server orders a day: a time that the clocks jump over is the
  /// moment of the jump, and one that comes twice is its first pass. Null when the device does not know the zone.
  DateTime? momentOf(String day, String time) {
    final wall = DateTime.parse('${day}T$time:00Z');
    final before = _offsetOf(timeZone, wall.subtract(const Duration(days: 1)));
    final after = _offsetOf(timeZone, wall.add(const Duration(days: 1)));
    if (before == null || after == null) return null;
    final early = wall.subtract(before);
    if (_offsetOf(timeZone, early) == before) return early;
    final late = wall.subtract(after);
    if (_offsetOf(timeZone, late) == after) return late;
    return _changeBetween(late, early, before);
  }

  /// The moment at which the clocks leave [offset], between [from], where they have it, and [to], where they do not. It
  /// finds one change: no zone changes twice in one day.
  DateTime _changeBetween(DateTime from, DateTime to, Duration offset) {
    var before = from.millisecondsSinceEpoch;
    var after = to.millisecondsSinceEpoch;
    while (after - before > 1) {
      final middle = (before + after) ~/ 2;
      if (_offsetOf(timeZone, _utc(middle)) == offset) {
        before = middle;
      } else {
        after = middle;
      }
    }
    return _utc(after);
  }

  static DateTime _utc(int milliseconds) => DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
}
