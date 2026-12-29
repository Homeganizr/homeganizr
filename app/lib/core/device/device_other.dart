/// What a phone has in place of a browser's own storage and history.
library;

import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// The values, read once at the start. A test has these alone.
final _kept = <String, String>{};
SharedPreferencesAsync? _stored;
Future<void> _written = Future.value();

/// Reads what the phone has stored. Without it, a value lasts until the app stops.
Future<void> loadStored() async {
  final stored = SharedPreferencesAsync();
  _kept.addAll({
    for (final MapEntry(:key, :value) in (await stored.getAll()).entries)
      if (value is String) key: value,
  });
  _stored = stored;
}

String? readStored(String key) => _kept[key];

void writeStored(String key, String value) {
  _kept[key] = value;
  unawaited(_store((stored) => stored.setString(key, value)));
}

void removeStored(String key) {
  _kept.remove(key);
  unawaited(_store((stored) => stored.remove(key)));
}

/// Writes that may not be lost: ends when this value and all before it are stored, and fails when they cannot be.
Future<void> storeNow(String key, String value) async {
  _kept[key] = value;
  await _written;
  await _stored?.setString(key, value);
}

/// Ends when everything asked for until now is stored, or was refused.
Future<void> storedUntilNow() => _written;

/// What the disk holds at this moment. The app and its refresh in the background each have their own [_kept].
Future<String?> readNow(String key) => SharedPreferencesAsync().getString(key);

/// One after the other. A phone that refuses keeps the value until the app stops.
Future<void> _store(Future<void> Function(SharedPreferencesAsync stored) work) {
  final stored = _stored;
  if (stored == null) return _written;
  return _written = _written.then((_) => work(stored)).then((_) {}, onError: (Object _) {});
}

/// There is no other tab.
void Function() watchStored(String key, void Function(String? value) changed) => () {};

/// Only a browser can load the app again on the screen that was open.
Object? readRouteExtra() => null;
