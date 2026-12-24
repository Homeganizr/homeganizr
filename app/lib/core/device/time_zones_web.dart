import 'dart:js_interop';

@JS('Intl')
external _Intl get _intl;

extension type _Intl._(JSObject _) implements JSObject {
  // ignore: non_constant_identifier_names
  external _Format DateTimeFormat();
  external JSArray<JSString> supportedValuesOf(String key);
}

extension type _Format._(JSObject _) implements JSObject {
  external _Resolved resolvedOptions();
}

extension type _Resolved._(JSObject _) implements JSObject {
  external String? get timeZone;
}

/// The browser's own time zone. Null when it does not say.
String? reportedTimeZone() {
  try {
    final zone = _intl.DateTimeFormat().resolvedOptions().timeZone;
    return zone == null || zone.isEmpty ? null : zone;
  } on Object {
    return null;
  }
}

/// Null in a browser without `Intl.supportedValuesOf`.
List<String>? listedTimeZones() {
  try {
    return [for (final zone in _intl.supportedValuesOf('timeZone').toDart) zone.toDart];
  } on Object {
    return null;
  }
}

@JS('Intl.DateTimeFormat')
extension type _ZoneFormat._(JSObject _) implements JSObject {
  external _ZoneFormat(String locale, _Options options);
  external JSArray<_Part> formatToParts(double milliseconds);
}

extension type _Options._(JSObject _) implements JSObject {
  external factory _Options({String timeZone, String timeZoneName});
}

extension type _Part._(JSObject _) implements JSObject {
  external String get type;
  external String get value;
}

final _formats = <String, _ZoneFormat?>{};

/// How far [timeZone] is ahead of UTC at the moment [at]. Null when the browser does not know the zone.
Duration? zoneOffset(String timeZone, DateTime at) {
  final format = _formats.putIfAbsent(timeZone, () {
    try {
      return _ZoneFormat('en-US', _Options(timeZone: timeZone, timeZoneName: 'longOffset'));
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
