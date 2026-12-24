import 'dart:async';
import 'dart:io';

import '../server/app_name.dart';
import 'live_socket.dart';

/// A phone's socket. It sends what a phone sends with each request (`SessionAdapter`): the session, the name of the app
/// and no `Origin`.
LiveSocket connect(
  Uri address, {
  required String? cookies,
  required void Function(Object? frame) onFrame,
  required void Function() onLost,
}) => _PhoneSocket(address, cookies, onFrame, onLost);

class _PhoneSocket implements LiveSocket {
  _PhoneSocket(Uri address, String? cookies, this._onFrame, this._onLost) {
    unawaited(_open(address, cookies));
  }

  /// A phone changes its network, and nothing tells the socket. A ping without an answer does.
  static const _ping = Duration(seconds: 30);

  /// Far more than the longest message, `me.updated`. The server never compresses, so a frame cannot grow either.
  static const _mostBytes = 1000 * 1000;

  final void Function(Object? frame) _onFrame;
  final void Function() _onLost;
  final _client = HttpClient()..userAgent = appName();
  WebSocket? _socket;
  bool _closed = false;

  Future<void> _open(Uri address, String? cookies) async {
    try {
      _socket = await WebSocket.connect(
        '$address',
        headers: {HttpHeaders.cookieHeader: ?cookies},
        customClient: _NoRedirects(_client),
        compression: CompressionOptions.compressionOff,
        maxPayloadLength: _mostBytes,
      );
      if (_closed) return close();
      _socket!.pingInterval = _ping;
      await _socket!.forEach((frame) {
        if (!_closed) _onFrame(frame);
      });
    } on Object {
      // Refused, or broken: both end below.
    }
    if (_closed) return;
    close();
    _onLost();
  }

  /// The client owns the connection while it is being made, and the socket after that.
  @override
  void close() {
    _closed = true;
    _client.close(force: true);
    unawaited(_socket?.close().then<void>((_) {}, onError: (Object _) {}));
  }
}

/// [WebSocket.connect] follows a redirect, with the cookie. It uses nothing but [openUrl] of its client.
class _NoRedirects implements HttpClient {
  _NoRedirects(this._client);
  final HttpClient _client;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      (await _client.openUrl(method, url))..followRedirects = false;

  @override
  Object? noSuchMethod(Invocation invocation) => throw UnsupportedError('only openUrl');
}
