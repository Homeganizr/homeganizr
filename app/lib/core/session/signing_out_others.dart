import 'dart:async';
import 'dart:math';

import '../device/tabs.dart';

/// Knows whether "Sign out everywhere else" is on its way, here or in another tab of this browser.
///
/// The server's answer replaces the browser's session, and every window of the old one is told that it ended. A window
/// can hear that before the browser has stored the new cookie. So nobody asks the server who is signed in until then.
/// What another tab says only delays that question. It never says who is signed in, and never skips the question.
class SigningOutOthers {
  SigningOutOthers(OpenTabLine open) {
    _line = open(_hear);
  }

  /// A tab that says nothing for this long is taken to be gone, and nothing waits longer than this.
  static const longestWait = Duration(seconds: 10);

  /// However much another script says.
  static const _mostTabs = 32;

  late final TabLine _line;
  final _here = <String>{};
  final _inTabs = <String, Timer>{};
  final _waiting = <void Function()>{};
  final _random = Random();

  // In a browser, `1 << 32` is 0.
  static const _most = 1 << 30;

  bool get onItsWay => _here.isNotEmpty || _inTabs.isNotEmpty;

  /// Around the request. It has settled when its answer is here, and with it the new cookie.
  Future<T> during<T>(Future<T> Function() send) async {
    final id = [for (var i = 0; i < 4; i++) _random.nextInt(_most).toRadixString(36)].join('-');
    _here.add(id);
    _line.post({'kind': 'started', 'id': id});
    try {
      return await send();
    } finally {
      _here.remove(id);
      _line.post({'kind': 'settled', 'id': id});
      _changed();
    }
  }

  /// Ends when nothing is on its way any more, or after [longestWait].
  Future<void> settled() {
    if (!onItsWay) return Future.value();
    final done = Completer<void>();
    late final Timer timer;
    late final void Function() check;
    void end() {
      timer.cancel();
      _waiting.remove(check);
      done.complete();
    }

    check = () {
      if (!onItsWay) end();
    };
    timer = Timer(longestWait, end);
    _waiting.add(check);
    return done.future;
  }

  void close() {
    _line.close();
    for (final timer in _inTabs.values) {
      timer.cancel();
    }
    _inTabs.clear();
    _here.clear();
    _changed();
  }

  void _hear(Object? message) {
    if (message case {'kind': final String kind, 'id': final String id} when id.isNotEmpty && id.length <= 64) {
      switch (kind) {
        case 'started':
          if (_inTabs.length >= _mostTabs && !_inTabs.containsKey(id)) return;
          _inTabs[id]?.cancel();
          _inTabs[id] = Timer(longestWait, () {
            _inTabs.remove(id);
            _changed();
          });
        case 'settled':
          _inTabs.remove(id)?.cancel();
      }
      _changed();
    }
  }

  void _changed() {
    for (final check in _waiting.toList()) {
      check();
    }
  }
}
