import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/api.dart';
import '../api/gen/homeganizr_api.dart';
import '../api/server_message.dart';
import '../device/device.dart';
import '../l10n/language.dart';
import '../query/query_hub.dart';
import 'session_epoch.dart';

part 'session.g.dart';

/// Who is signed in.
@immutable
sealed class SessionState {
  const SessionState();

  /// The member and their household, or null when nobody is signed in or the app does not know yet.
  Me? get me => null;
}

/// The app asks the server who is signed in. When [failed], it got no answer: offer to try again with `Session.refresh`.
final class SessionUnknown extends SessionState {
  const SessionUnknown({this.failed = false});
  final bool failed;
}

final class SignedOut extends SessionState {
  const SignedOut({this.onPurpose = false});

  /// "Sign out" was pressed in this window. The next sign-in opens Now, not the place where the member was.
  final bool onPurpose;
}

final class SignedIn extends SessionState {
  const SignedIn(this.me, this.epoch);
  @override
  final Me me;

  /// See [SessionEpoch]. The same member who signs in again has another epoch.
  final int epoch;
}

/// The one place that knows who is signed in. The browser keeps the session cookie; this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// What cluster 2 adds here is listed in app/README.md, "Session and live connection".
@Riverpod(keepAlive: true)
class Session extends _$Session {
  /// How long a sign-out, and the check after `session.ended`, wait for the server.
  static const patience = Duration(seconds: 10);
  static const _staleAfter = Duration(minutes: 1);

  CancelToken? _reading;
  Duration _readAt = Duration.zero;
  Future<bool>? _check;
  Future<void>? _signingOut;
  bool _leaving = false;
  bool _entering = false;

  SessionEpoch get _epoch => ref.read(sessionEpochProvider);
  QueryHub get _queries => ref.read(queryHubProvider);
  Duration get _elapsed => ref.read(deviceTimeProvider).elapsed();
  SessionClient get _server => ref.read(apiProvider).session;

  @override
  SessionState build() {
    final epoch = _epoch;
    epoch.onNotSignedIn = (sentIn) {
      if (sentIn == epoch.number && state is! SignedOut) _end();
    };
    ref.onDispose(() {
      epoch.onNotSignedIn = null;
      _reading?.cancel();
    });
    scheduleMicrotask(() => unawaited(refresh()));
    return const SessionUnknown();
  }

  /// Asks the server who is signed in. A question on its way is given up.
  Future<void> refresh() async {
    if (!ref.mounted) return;
    _reading?.cancel();
    final reading = _reading = CancelToken();
    final sameSession = _epoch.mark();
    if (state case SessionUnknown(failed: true)) state = const SessionUnknown();
    Me? me;
    try {
      me = await _server.getMe(cancelToken: reading);
    } on Object {
      // "Not signed in" has ended the session already. Any other failure leaves a member where they are.
    }
    if (!ref.mounted || reading != _reading || !sameSession()) return;
    _reading = null;
    if (me != null) {
      _readAt = _elapsed;
      _found(me);
    } else if (state is SessionUnknown) {
      state = const SessionUnknown(failed: true);
    }
  }

  /// The window came back to the front. Another tab may have signed in or out meanwhile.
  void windowShown() {
    if (_reading != null || _entering || _signingOut != null) return;
    if (state is SessionUnknown || _elapsed - _readAt >= _staleAfter) unawaited(refresh());
  }

  /// Signs in with an email and a password. See [enter] for what it answers and throws.
  Future<bool> signIn({required String email, required String password}) => enter(
    () => _server.signIn(
      body: SignInRequest(email: email, password: password),
    ),
  );

  /// Starts a session with the answer to [send]: a sign-in, a confirmed household, an accepted invite, a new password.
  /// These requests all set the session cookie, so they share one slot. While one is on its way, this answers false and
  /// sends nothing. A failure of [send] goes to the caller. When [send] gives null, no session starts.
  Future<bool> enter(Future<Me?> Function() send) async {
    if (_entering) return false;
    _entering = true;
    try {
      // The answer to a sign-out clears the cookie. It may not come after the answer that sets the new one.
      while (_signingOut != null) {
        await _signingOut!.catchError((Object _) {});
      }
      final me = await send();
      if (me != null && ref.mounted) _start(me);
      return true;
    } finally {
      _entering = false;
    }
  }

  /// Ends the session on this device. It throws a [RequestFailure] when the member is still signed in after all.
  /// While one sign-out is on its way, another call sends nothing and waits for the same answer.
  Future<void> signOut() {
    final going = _signingOut;
    if (going != null) return going;
    final request = _signOut();
    _signingOut = request;
    // `then`, not `whenComplete`: the failure is for the caller alone.
    unawaited(request.then((_) => _signingOut = null, onError: (Object _) => _signingOut = null));
    return request;
  }

  Future<void> _signOut() async {
    final sameSession = _epoch.mark();
    // Cluster 2: what must reach the server first (counts, pictures), for at most 3 seconds.
    //
    // This is known before the request goes: `session.ended` can come before the answer.
    _leaving = true;
    final cancel = CancelToken();
    final timer = Timer(patience, cancel.cancel);
    try {
      await _server.signOut(cancelToken: cancel);
      if (sameSession()) _end();
    } on Object {
      // When the session ended meanwhile, the member is signed out, whatever this answer says.
      if (!sameSession()) return;
      _leaving = false;
      rethrow;
    } finally {
      timer.cancel();
    }
  }

  /// `me.updated` of the live connection.
  void updated(Me me) {
    if (state.me?.member.id == me.member.id) _found(me);
  }

  /// `session.ended` of the live connection. Answers whether the live connection is to open again.
  ///
  /// The session of this window ended, but the browser can hold a new one: another tab signed in again. So the server
  /// is asked, one question at a time.
  Future<bool> ended() {
    if (_leaving) {
      _end();
      return Future.value(false);
    }
    return _check ??= _checkSession().whenComplete(() => _check = null);
  }

  Future<bool> _checkSession() async {
    final sameSession = _epoch.mark();
    final cancel = CancelToken();
    final timer = Timer(patience, cancel.cancel);
    Me? me;
    try {
      me = await _server.getMe(cancelToken: cancel);
    } on Object {
      // No answer: the next try of the live connection finds out.
    } finally {
      timer.cancel();
    }
    if (!ref.mounted || !sameSession()) return false;
    if (me != null && me.member.id != state.me?.member.id) {
      _end();
      return false;
    }
    if (me != null) _found(me);
    return true;
  }

  /// A copy of the member arrived.
  void _found(Me me) {
    final held = state.me;
    // Another member: another tab signed in. That is a new session, not a change of this one.
    if (held == null || held.member.id != me.member.id) return _start(me);
    if (me.version <= held.version) return;
    state = SignedIn(me, _epoch.number);
    final before = ref.read(currentLanguageProvider);
    _useLanguageOf(me);
    final changed =
        before != ref.read(currentLanguageProvider) ||
        held.member.language != me.member.language ||
        held.member.timeFormat != me.member.timeFormat;
    if (changed) _queries.languageChanged();
  }

  void _start(Me me) {
    _forget();
    _useLanguageOf(me);
    state = SignedIn(me, _epoch.number);
    _queries.sessionStarted();
  }

  void _end() {
    final onPurpose = _leaving;
    _forget();
    state = SignedOut(onPurpose: onPurpose);
  }

  /// Nothing of the session before reaches the next one.
  void _forget() {
    _epoch.next();
    _leaving = false;
    _reading?.cancel();
    _reading = null;
    _readAt = _elapsed;
    _queries.sessionEnded();
  }

  void _useLanguageOf(Me me) => ref.read(currentLanguageProvider.notifier).choose(me.member.language.toJson());
}

/// The member who is signed in, with their household. Null when nobody is.
@Riverpod(keepAlive: true)
Me? me(Ref ref) => ref.watch(sessionProvider).me;
