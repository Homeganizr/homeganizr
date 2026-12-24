/// What only the browser has. A phone has none of it yet, and everything in the app works without.
library;

final _kept = <String, String>{};

/// Kept until the app stops: the phone apps bring the storage of the device.
String? readStored(String key) => _kept[key];

void writeStored(String key, String value) => _kept[key] = value;

/// None: the phone apps bring the list.
List<String> timeZoneNames() => const [];

/// Null: the device cannot tell. The phone apps bring a list of time zones.
Duration? zoneOffset(String timeZone, DateTime at) => null;

/// An app on a phone is no page: its shop brings the new version.
const void Function()? reloadPage = null;

/// Only a browser can load the app again on the screen that was open.
Object? readRouteExtra() => null;
