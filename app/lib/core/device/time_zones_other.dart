import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_10y.dart' as current;
import 'package:timezone/data/latest_all.dart' as all;
import 'package:timezone/timezone.dart' as tz;

String? _reported;

/// Asks the phone for its time zone, once. A phone that is moved to another zone tells it at the next start.
Future<void> loadTimeZone() async {
  final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
  if (zone.isNotEmpty) _reported = zone;
}

String? reportedTimeZone() => _reported;

/// The names in use now. A few old ones are among them; `DeviceTimeZones.choices` gives those their current name.
List<String>? listedTimeZones() => _listed;

final List<String> _listed = () {
  current.initializeTimeZones();
  final names = [
    for (final name in tz.timeZoneDatabase.locations.keys)
      if (name.contains('/') && !name.startsWith('Etc/')) name,
  ];
  // The package has one database for the whole app, and the offsets need the one with every name.
  all.initializeTimeZones();
  return names;
}();

/// Every zone that the server can name, by its old names too. Null for any other.
Duration? zoneOffset(String timeZone, DateTime at) => _zones[timeZone]?.timeZone(at.millisecondsSinceEpoch).offset;

final Map<String, tz.Location> _zones = () {
  all.initializeTimeZones();
  return {...tz.timeZoneDatabase.locations};
}();
