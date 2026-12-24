import 'dart:js_interop';

import 'live_socket.dart';

/// The browser's own socket. The channel of `web_socket_channel` cannot close a connection that is still being made: it
/// waits for the handshake first, and a slow one would outlive the session.
@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external factory _WebSocket(String url);
  external set onmessage(JSFunction? listener);
  external set onclose(JSFunction? listener);
  external void close();
}

extension type _Message._(JSObject _) implements JSObject {
  external JSAny? get data;
}

LiveSocket connect(
  Uri address, {
  required String? cookies,
  required void Function(Object? frame) onFrame,
  required void Function() onLost,
}) {
  final socket = _WebSocket(address.toString());
  socket.onmessage = ((_Message message) => onFrame(message.data.dartify())).toJS;
  // A refused handshake and a lost connection both end here.
  socket.onclose = ((JSAny? _) => onLost()).toJS;
  return _WebLiveSocket(socket);
}

class _WebLiveSocket implements LiveSocket {
  _WebLiveSocket(this._socket);
  final _WebSocket _socket;

  @override
  void close() {
    _socket
      ..onmessage = null
      ..onclose = null
      ..close();
  }
}
