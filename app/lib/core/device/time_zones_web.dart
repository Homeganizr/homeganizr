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
