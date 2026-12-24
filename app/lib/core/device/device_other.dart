/// What only the browser has. A phone has none of it yet, and everything in the app works without.
library;

final _kept = <String, String>{};

/// Kept until the app stops: the phone apps bring the storage of the device.
String? readStored(String key) => _kept[key];

void writeStored(String key, String value) => _kept[key] = value;

void removeStored(String key) => _kept.remove(key);

/// There is no other tab.
void Function() watchStored(String key, void Function(String? value) changed) => () {};

/// Null: the device cannot tell. The phone apps bring a list of time zones.
Duration? zoneOffset(String timeZone, DateTime at) => null;

/// Only a browser can load the app again on the screen that was open.
Object? readRouteExtra() => null;
