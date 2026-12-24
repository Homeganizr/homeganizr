import 'dart:convert';
import 'dart:js_interop';
import 'dart:math';

import 'device_web.dart';
import 'tabs.dart';

// The names of the React app: a tab of each understands the other.
const _channelName = 'homeganizr-session-others';
const _storageKey = 'homeganizr.session-others';

/// A `BroadcastChannel` where the browser has one, and otherwise the storage events, which every other tab gets. Where
/// neither works, nothing is sent or heard.
TabLine openTabLine(void Function(Object? message) listen) {
  try {
    return _ChannelLine(listen);
  } on Object {
    return _StorageLine(listen);
  }
}

class _ChannelLine implements TabLine {
  _ChannelLine(void Function(Object? message) listen) {
    _channel.onmessage = ((_Message event) => listen(event.data?.dartify())).toJS;
  }

  final _channel = _Channel(_channelName);

  @override
  void post(Map<String, Object?> message) {
    try {
      _channel.postMessage(message.jsify());
    } on Object {
      // A closed channel: the other tabs do not wait.
    }
  }

  @override
  void close() => _channel.close();
}

class _StorageLine implements TabLine {
  _StorageLine(void Function(Object? message) listen) {
    _stop = watchStored(_storageKey, (value) {
      if (value == null) return;
      try {
        listen(jsonDecode(value));
      } on FormatException {
        // Not ours.
      }
    });
  }

  late final void Function() _stop;

  @override
  void post(Map<String, Object?> message) {
    // A new value each time, so that the same message twice is heard twice. Nothing stays.
    writeStored(_storageKey, jsonEncode({...message, 'n': Random().nextDouble()}));
    removeStored(_storageKey);
  }

  @override
  void close() => _stop();
}

@JS('BroadcastChannel')
extension type _Channel._(JSObject _) implements JSObject {
  external _Channel(String name);
  external set onmessage(JSFunction listener);
  external void postMessage(JSAny? message);
  external void close();
}

extension type _Message._(JSObject _) implements JSObject {
  external JSAny? get data;
}
