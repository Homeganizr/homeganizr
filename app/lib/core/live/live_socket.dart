import '../api/api.dart';
import 'live_socket_other.dart' if (dart.library.js_interop) 'live_socket_web.dart' as platform;

/// One WebSocket. Nothing is ever sent through it: the server closes a connection that sends.
abstract interface class LiveSocket {
  /// Closes at once, also while the connection is still being made. Nothing is heard afterwards.
  void close();
}

/// Starts to open a socket. Neither function is called before this returns.
typedef OpenLiveSocket = LiveSocket Function({
  required void Function(Object? frame) onFrame,
  required void Function() onLost,
});

/// The address of the live connection on the server at [origin]: `wss` for `https`, `ws` for `http`.
Uri liveAddress(String origin) => Uri.parse('${origin.replaceFirst('http', 'ws')}/api/v1/live');

LiveSocket openLiveSocket({required void Function(Object? frame) onFrame, required void Function() onLost}) =>
    platform.connect(liveAddress(apiOrigin), onFrame: onFrame, onLost: onLost);
