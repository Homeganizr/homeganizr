import 'dart:async';
import 'dart:math';

import '../api/gen/homeganizr_api.dart';
import '../api/live_message.dart';
import '../report_error.dart';
import 'live_socket.dart';

/// The one connection of a session. It stays open until [close], and opens again by itself after a drop.
///
/// A try has succeeded once the server has said `hello`. Nothing here shows on a screen, and no message goes to a log.
class LiveConnection {
  LiveConnection({
    required this.openSocket,
    required this.onMessage,
    required this.onReady,
    required this.onFailedTry,
    double Function()? random,
  }) : _random = random ?? Random().nextDouble {
    _connect();
  }

  /// The pause before the next try starts at [firstPause] and doubles up to [longestPause]. Each pause is drawn between
  /// half and all of it, so that the windows of a household do not all come back at the same moment.
  static const firstPause = Duration(seconds: 1);
  static const longestPause = Duration(seconds: 30);

  /// A try without `hello` by then has failed.
  static const helloWithin = Duration(seconds: 10);

  /// The pauses start over only after a connection that stayed open this long after its `hello`. So a server that
  /// accepts and drops cannot make every window read everything again and again.
  static const stableAfter = Duration(seconds: 30);

  final OpenLiveSocket openSocket;

  /// Each message of the contract, `hello` included.
  final void Function(WSMessage message) onMessage;

  /// The first `hello` of a connection, after [onMessage]. `first` is false once a try has failed or a connection has
  /// dropped.
  final void Function({required bool first}) onReady;

  /// A browser cannot say why a try was refused. The session has to ask who is signed in.
  final void Function() onFailedTry;

  final double Function() _random;

  LiveSocket? _socket;
  Timer? _next;
  Timer? _deadline;
  Timer? _stable;
  int _failures = 0;
  bool _first = true;
  bool _closed = false;

  static Duration pauseAfter(int failures, double Function() random) {
    final full = min(longestPause.inMilliseconds, firstPause.inMilliseconds * pow(2, min(failures, 10)).toInt());
    return Duration(milliseconds: (full / 2 + random() * full / 2).round());
  }

  void close() {
    _closed = true;
    _next?.cancel();
    _release();
  }

  /// Opens a new connection now. Its `hello` makes everything on screen read again.
  void reconnect() {
    if (_closed) return;
    _next?.cancel();
    _release();
    _first = false;
    _connect();
  }

  /// The app was away: the socket may be dead without a word, and a pause may be running. Opens a new one now.
  void wake() {
    _failures = 0;
    reconnect();
  }

  void _release() {
    _deadline?.cancel();
    _stable?.cancel();
    final socket = _socket;
    _socket = null;
    socket?.close();
  }

  void _connect() {
    var greeted = false;
    late final LiveSocket socket;
    // What an old socket still says is not heard.
    bool isOpen() => !_closed && identical(_socket, socket);

    void lost() {
      if (!isOpen()) return;
      _release();
      _first = false;
      _next = Timer(pauseAfter(_failures, _random), _connect);
      _failures += 1;
      if (!greeted) onFailedTry();
    }

    void hear(Object? frame) {
      if (!isOpen()) return;
      final message = readLiveMessage(frame);
      if (message == null || message is WSMessageUnknown) {
        reportError(const FormatException(), 'live message');
        return;
      }
      onMessage(message);
      if (message is! WSHello || greeted || !isOpen()) return;
      greeted = true;
      _deadline?.cancel();
      _stable = Timer(stableAfter, () => _failures = 0);
      final first = _first;
      _first = false;
      onReady(first: first);
    }

    _socket = socket = openSocket(onFrame: hear, onLost: lost);
    _deadline = Timer(helloWithin, lost);
  }
}
