/// What only the browser has: its storage and its history.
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
