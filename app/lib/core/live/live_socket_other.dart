import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'live_socket.dart';

/// For the phone apps. They have no cookie yet, so the server refuses this connection until they sign in another way.
LiveSocket connect(Uri address, {required void Function(Object? frame) onFrame, required void Function() onLost}) {
  final channel = WebSocketChannel.connect(address);
  // The stream reports the same failure.
  channel.ready.ignore();
  return _ChannelLiveSocket(channel, channel.stream.listen(onFrame, onError: (Object _) {}, onDone: onLost));
}

class _ChannelLiveSocket implements LiveSocket {
  _ChannelLiveSocket(this._channel, this._messages);
  final WebSocketChannel _channel;
  final StreamSubscription<Object?> _messages;

  @override
  void close() {
    unawaited(_messages.cancel());
    unawaited(_channel.sink.close());
  }
}
