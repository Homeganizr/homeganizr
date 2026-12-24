/// What only the browser has: its storage, its history and its list of time zones.
library;

import 'dart:convert';
import 'dart:js_interop';

@JS('localStorage')
external _Storage get _localStorage;

extension type _Storage._(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

@JS('window.addEventListener')
external void _addListener(String type, JSFunction listener);

@JS('window.removeEventListener')
external void _removeListener(String type, JSFunction listener);

extension type _StorageEvent._(JSObject _) implements JSObject {
  external String? get key;
  external String? get newValue;
}

/// Null when nothing is stored, or when the browser refuses its storage.
String? readStored(String key) {
  try {
    return _localStorage.getItem(key);
  } on Object {
    return null;
  }
}

/// Does nothing when the browser refuses its storage: the choice then lasts until the page closes.
void writeStored(String key, String value) {
  try {
    _localStorage.setItem(key, value);
  } on Object {
    // Blocked or full.
  }
}

void removeStored(String key) {
  try {
    _localStorage.removeItem(key);
  } on Object {
    // Blocked: nothing is there.
  }
}

/// The browser tells only the other tabs of a change.
void Function() watchStored(String key, void Function(String? value) changed) {
  final listener = ((_StorageEvent event) {
    if (event.key == key) changed(event.newValue);
  }).toJS;
  _addListener('storage', listener);
  return () => _removeListener('storage', listener);
}

@JS('history.state')
external JSAny? get _historyState;

/// The `extra` that go_router gave to the entry of the browser's history that is open, or null. Flutter's engine puts
/// what go_router reports (`RouteMatchListCodec`) in `state` of its own object.
Object? readRouteExtra() {
  try {
    return switch (_historyState.dartify()) {
      {'state': {'state': {'codec': 'json', 'encoded': final String extra}}} => jsonDecode(extra),
      _ => null,
    };
  } on Object {
    return null;
  }
}

@JS('Intl.DateTimeFormat')
extension type _Format._(JSObject _) implements JSObject {
  external _Format(String locale, _Options options);
  external JSArray<_Part> formatToParts(double milliseconds);
}

extension type _Options._(JSObject _) implements JSObject {
  external factory _Options({String timeZone, String timeZoneName});
}

extension type _Part._(JSObject _) implements JSObject {
  external String get type;
  external String get value;
}

final _formats = <String, _Format?>{};

/// How far [timeZone] is ahead of UTC at the moment [at]. Null when the browser does not know the zone.
Duration? zoneOffset(String timeZone, DateTime at) {
  final format = _formats.putIfAbsent(timeZone, () {
    try {
      return _Format('en-US', _Options(timeZone: timeZone, timeZoneName: 'longOffset'));
    } on Object {
      return null;
    }
  });
  if (format == null) return null;
  for (final part in format.formatToParts(at.millisecondsSinceEpoch.toDouble()).toDart) {
    if (part.type == 'timeZoneName') return _offset(part.value);
  }
  return null;
}

/// The offset is "GMT", or "GMT±hh:mm" with seconds for some offsets of the past.
Duration _offset(String name) {
  final match = RegExp(r'^GMT([+-])(\d{2}):(\d{2})(?::(\d{2}))?$').firstMatch(name);
  if (match == null) return Duration.zero;
  final size = Duration(
    hours: int.parse(match[2]!),
    minutes: int.parse(match[3]!),
    seconds: int.parse(match[4] ?? '0'),
  );
  return match[1] == '-' ? -size : size;
}
