import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/api.dart';
import '../api/gen/homeganizr_api.dart';
import '../api/server_message.dart';
import '../device/device.dart';
import '../device/tabs.dart';
import '../device/window.dart';
import '../l10n/language.dart';
import '../query/query_hub.dart';
import '../report_error.dart';
import '../server/server_origin.dart';
import '../server/server_record.dart';
import 'before_sign_out.dart';
import 'not_saved.dart';
import 'pending_language.dart';
import 'session_epoch.dart';
import 'signing_out_others.dart';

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

/// The server has no household yet: it waits for its first run.
final class NotSetUp extends SessionState {
  const NotSetUp();
}

final class SignedOut extends SessionState {
  const SignedOut({this.onPurpose = false, this.afterFirstRun = false, this.accountDeleted = false});

  /// "Sign out" was pressed in this window. The next sign-in opens Now, not the place where the member was.
  final bool onPurpose;

  /// This window showed the first run, and the server has its household meanwhile. The sign-in screen says so.
  final bool afterFirstRun;

  /// The member deleted their account in this window. The sign-in screen says so.
  final bool accountDeleted;
}

final class SignedIn extends SessionState {
  const SignedIn(this.me, this.epoch);
  @override
  final Me me;

  /// See [SessionEpoch]. The same member who signs in again has another epoch.
  final int epoch;
}

/// The one place that knows who is signed in. The browser, or on a phone the [ServerRecord], keeps the session cookie;
/// this code never sees it.
///
/// Two rules decide what reaches the state:
///
/// - The epoch. Every request notes it when it starts, and its answer counts only while the epoch is the same.
/// - The version. Every copy of the member has one. A copy that is not newer than the one held changes nothing,
///   whatever the order in which they arrive.
///
/// A language that the member chose here, and that the server has not confirmed, lies over every copy. The first copy
/// that shows the same language confirms it.
@Riverpod(keepAlive: true)
class Session extends _$Session {
  /// How long a sign-out, and the check after `session.ended`, wait for the server.
  static const patience = Duration(seconds: 10);

  /// How long a change of server waits for the sign-out at the old one.
  static const leavingPatience = Duration(seconds: 3);
  static const _staleAfter = Duration(minutes: 1);

  late SigningOutOthers _others;

  /// The last copy of the member, as the server sent it. The state shows it with the pending language on top.
  Me? _held;

  /// The language of the save that is on its way in this session. There is never more than one, so that the server gets
  /// the choices in their order.
  String? _sending;

  /// A save was asked for while one was on its way. When that one is over, what still waits is sent.
  bool _sendAgain = false;
  final _saveTimers = <Timer>{};
  CancelToken? _reading;
  Duration _readAt = Duration.zero;
  Future<bool>? _check;

  /// One press of "Sign out": the waits, and the request.
  Future<void>? _signingOut;
  SignOutWait? _wait;

  /// How often [moveTo] was asked for.
  int _choices = 0;

  /// The request alone. It can still be on its way in the next session.
  Future<void>? _signOutRequest;
  bool _leaving = false;

  /// The request that deletes the member's account is on its way.
  bool _deleting = false;

  /// The request of [enter] that is on its way: it completes with it.
  Completer<void>? _entering;

  SessionEpoch get _epoch => ref.read(sessionEpochProvider);
  QueryHub get _queries => ref.read(queryHubProvider);
  Duration get _elapsed => ref.read(deviceTimeProvider).elapsed();
  PendingLanguageStore get _pending => PendingLanguageStore(ref.read(deviceStorageProvider));
  SignOutJobs get _jobs => ref.read(signOutJobsProvider);
  NotSavedKinds get _notSaved => ref.read(notSavedProvider.notifier);
  SessionClient get _server => ref.read(apiProvider).session;
  ServerRecord get _record => ref.read(serverRecordProvider);

  /// Whether the app still has to find out if anybody can be signed in here.
  bool get _isOpen => state is SessionUnknown || state is NotSetUp;

  @override
  SessionState build() {
    // Another server is another session, and nobody is known there yet.
    final origin = ref.watch(serverOriginProvider);
    _held = null;
    _reading = null;
    _check = null;
    _signingOut = null;
    _signOutRequest = null;
    _entering = null;
    _leaving = false;
    _deleting = false;
    _wait?.stop();
    _wait = null;
    _sending = null;
    _sendAgain = false;
    _jobs.stop();
    final epoch = _epoch;
    epoch.onNotSignedIn = (sentIn, {required replaced}) {
      if (sentIn == epoch.number && state is SignedIn) _notSignedIn(replaced: replaced);
    };
    final others = _others = SigningOutOthers(ref.read(tabLineProvider));
    ref.onDispose(() {
      epoch.onNotSignedIn = null;
      others.close();
      for (final timer in _saveTimers) {
        timer.cancel();
      }
      _saveTimers.clear();
      _reading?.cancel();
      epoch.next();
    });
    if (origin != null) scheduleMicrotask(() => unawaited(refresh()));
    return const SessionUnknown();
  }

  /// Asks the server who is signed in. A question on its way is given up.
  Future<void> refresh() async {
    if (!ref.mounted) return;
    _reading?.cancel();
    final reading = _reading = CancelToken();
    final sameSession = _epoch.mark();
    if (state case SessionUnknown(failed: true)) state = const SessionUnknown();
    bool isCurrent() => ref.mounted && reading == _reading && sameSession();
    var (:me, :nobody) = await _ask(reading);
    if (nobody && isCurrent() && _isOpen && _others.onItsWay) {
      // That was perhaps only the old cookie: see [SigningOutOthers].
      await _others.settled();
      if (!isCurrent()) return;
      (:me, :nobody) = await _ask(reading);
    }
    final setUp = nobody && isCurrent() && _isOpen ? await _askIfSetUp(reading) : null;
    // This can be the household that a request on its way has just set up. When it starts a session, this question is over.
    if (setUp == true) await _entering?.future;
    // "Not signed in" has ended the session of a member already. Any other failure leaves them where they are.
    if (!isCurrent()) return;
    if (setUp == true) return _end();
    _reading = null;
    if (me != null) {
      _readAt = _elapsed;
      _found(me);
    } else if (setUp == false) {
      state = const NotSetUp();
    } else if (state is SessionUnknown) {
      state = const SessionUnknown(failed: true);
    }
  }

  /// Asks the server who the browser is signed in as, never a cache. Without an answer, neither is known.
  Future<({Me? me, bool nobody})> _ask(CancelToken cancel) async {
    final record = _record;
    final turn = record.turn;
    try {
      final me = await _server.getMe(
        cancelToken: cancel,
        options: Options(headers: {'Cache-Control': 'no-cache'}),
      );
      return (me: me, nobody: false);
    } on ServerMessage catch (refusal) {
      // The question can have carried a session that was replaced meanwhile.
      return (me: null, nobody: refusal.code == 'not_signed_in' && record.turn == turn);
    } on Object {
      return (me: null, nobody: false);
    }
  }

  /// Asks the server whether it has its household. Without an answer: null.
  Future<bool?> _askIfSetUp(CancelToken cancel) async {
    try {
      await _server.getSetup(cancelToken: cancel);
      return false;
    } on ServerMessage catch (refusal) {
      return refusal.code == 'not_found' ? true : null;
    } on Object {
      return null;
    }
  }

  /// A request of this session was answered "not signed in". That ends the session at once, unless "Sign out everywhere
  /// else" is replacing it, or has just done so: then the request may only have carried the old cookie, and the server is
  /// asked again.
  void _notSignedIn({required bool replaced}) {
    if (_deleting) return unawaited(_endedWhileDeleting());
    if (!_others.onItsWay && !replaced) return _end();
    unawaited(
      ended().then((goesOn) {
        if (goesOn && ref.mounted) _queries.connected(first: false);
      }),
    );
  }

  /// Goes to the server at [origin], on a phone. A session at the server before is first signed out there, with
  /// [leavingPatience] at most. Whatever comes of that, the cookies of that server are then forgotten.
  ///
  /// Only the latest choice counts, and only while it is wanted: cancel [abandoned] when the member leaves the screen
  /// where they made it. The wait then ends, and the app stays where it is.
  Future<void> moveTo(String origin, {required CancelToken abandoned}) async {
    final record = _record;
    final choice = ++_choices;
    final sameServer = record.mark();
    if (origin != record.origin && record.hasSession) {
      final cancel = CancelToken();
      final timer = Timer(leavingPatience, cancel.cancel);
      unawaited(abandoned.whenCancel.then((_) => cancel.cancel()));
      // It leaves in the moment of this call, for the server that the record still names. The adapter gives its cookies
      // to that server alone, and follows no redirect.
      final request = _signOutRequest = sendAtOnce(ref, 'DELETE', '/api/v1/session', cancelToken: cancel);
      try {
        await request;
      } on Object {
        // A server that cannot be reached is left all the same.
      } finally {
        timer.cancel();
        if (identical(_signOutRequest, request)) _signOutRequest = null;
      }
    }
    if (choice != _choices || abandoned.isCancelled || !sameServer()) return;
    record.moveTo(origin);
  }

  /// Sends "Sign out everywhere else". Send it through this and in no other way: until [send] is answered, this window
  /// and the other tabs of the browser do not take the end of their old session for the end of the new one.
  Future<T> signOutOthers<T>(Future<T> Function() send) => _others.during(send);

  /// Changes the language at once and remembers it on this device. When a member is signed in, it is also saved on their
  /// account, in a way that outlives the page. A refusal brings the earlier language back. Without an answer, the choice
  /// stays, and is sent again when the live connection returns ([connected]) or the app starts the next time. While an
  /// earlier save is on its way, the choice is sent when that one is over. It never throws.
  Future<void> chooseLanguage(String code) async {
    if (!supportedLanguages.any((one) => one.languageCode == code)) return;
    final held = _held;
    if (held == null) return ref.read(currentLanguageProvider.notifier).choose(code);
    if (state.me?.member.language.toJson() == code) return;
    _pending.write(PendingLanguage(member: held.member.id, language: code, after: held.version));
    // Not `_show`: going back to the language of the account is a choice too, until the server has confirmed it. An
    // earlier save can still be on its way.
    state = SignedIn(_inLanguage(held, code), _epoch.number);
    ref.read(currentLanguageProvider.notifier).choose(code);
    await _saveLanguage(code);
  }

  Future<void> _saveLanguage(String code) async {
    if (_sending != null) {
      _sendAgain = true;
      return;
    }
    final sameSession = _epoch.mark();
    _sending = code;
    final cancel = CancelToken();
    // A save that never gets its answer must not keep the choice from being sent again.
    final timer = Timer(patience, cancel.cancel);
    _saveTimers.add(timer);
    try {
      final answer = await sendAtOnce(ref, 'PATCH', '/api/v1/me', body: {'language': code}, cancelToken: cancel);
      final me = Me.fromJson(answer! as Map<String, Object?>);
      if (!ref.mounted || !sameSession() || me.member.id != _held?.member.id) return;
      // The save was stored, so its answer confirms the choice also when a newer copy is here already.
      if (_pending.read()?.language == me.member.language.toJson()) _pending.clear();
      if (me.version > _held!.version) return _found(me);
      _show();
    } on NoAnswer {
      // It may have arrived. The choice stays pending.
    } on RequestFailure {
      if (!ref.mounted || !sameSession()) return;
      // A copy that came meanwhile may have confirmed it, or a later choice took its place.
      if (_pending.read()?.language != code) return;
      _pending.clear();
      _show();
    } on Object catch (error) {
      reportError(error, 'language');
    } finally {
      timer.cancel();
      _saveTimers.remove(timer);
      if (ref.mounted && sameSession()) {
        _sending = null;
        if (_sendAgain) connected();
      }
    }
  }

  /// The live connection is open. A choice of a language that still waits for its save is sent again. While a save is on
  /// its way, that waits until it is over. Nothing else sends it again, so a server that cannot be reached is not asked
  /// over and over.
  void connected() {
    if (_sending != null) {
      _sendAgain = true;
      return;
    }
    _sendAgain = false;
    final pending = _pending.read();
    if (pending == null || pending.member != _held?.member.id) return;
    unawaited(_saveLanguage(pending.language));
  }

  /// The window came back to the front. Another tab may have signed in or out meanwhile.
  void windowShown() {
    if (_reading != null || _entering != null || _signingOut != null || _signOutRequest != null) return;
    if (_isOpen || _elapsed - _readAt >= _staleAfter) unawaited(refresh());
  }

  /// Signs in with an email and a password. See [enter] for what it answers and throws. A member who has two-step sign-in
  /// on is not signed in yet: it throws a [SecondStepNeeded], and [completeSignIn] is next.
  Future<bool> signIn({required String email, required String password}) => enter(
    () => _server.signIn(
      body: SignInRequest(email: email, password: password),
    ),
  );

  /// The second step of a sign-in, with the proof of a [SecondStepNeeded] and a code. See [enter] for what it answers and
  /// throws.
  Future<bool> completeSignIn({required String proof, required String code, CancelToken? cancelToken}) => enter(
    () => _server.completeSignIn(
      body: CompleteSignInRequest(proof: proof, code: TwoStepCode(code)),
      cancelToken: cancelToken,
    ),
  );

  /// Sets up the household of a new server, and signs its owner in. See [enter] for what it answers and throws. When the
  /// server has its household already it answers false, and the session asks who is signed in: another window of this
  /// browser may have set it up.
  Future<bool> setUp(SetupRequest request) async {
    final sameServer = _record.mark();
    try {
      return await enter(() => _server.setUpHousehold(body: request));
    } on ServerMessage catch (refusal) {
      if (refusal.code != 'not_found') rethrow;
      if (sameServer()) await refresh();
      // Without an answer, the first run is over all the same.
      if (ref.mounted && sameServer() && state is NotSetUp) state = const SessionUnknown(failed: true);
      return false;
    }
  }

  /// Starts a session with the answer to [send]: a sign-in, a first run, an accepted invite, a new password.
  /// These requests all set the session cookie, so they share one slot. While one is on its way, this answers false and
  /// sends nothing. A failure of [send] goes to the caller. When [send] gives null, no session starts.
  ///
  /// What was typed is for the server of this moment. When the member goes to another one meanwhile, this answers false:
  /// nothing more is sent, and an answer that still comes starts no session and leads to no second step.
  Future<bool> enter(Future<Me?> Function() send) async {
    if (_entering != null) return false;
    final entering = _entering = Completer();
    final sameServer = _record.mark();
    try {
      // The answer to a sign-out clears the cookie. It may not come after the answer that sets the new one.
      while (_signOutRequest != null) {
        await _signOutRequest!.catchError((Object _) {});
        if (!sameServer()) return false;
      }
      final me = await send();
      if (!sameServer()) return false;
      if (me != null && ref.mounted) _start(me);
      return true;
    } on SecondStepNeeded {
      if (!sameServer()) return false;
      rethrow;
    } finally {
      if (identical(_entering, entering)) _entering = null;
      entering.complete();
    }
  }

  /// Whether the sign-out request is on its way. Start nothing new under this session any more.
  bool get isSigningOut => _leaving;

  /// Ends the session on this device. It throws a [RequestFailure] when the member is still signed in after all.
  /// While one sign-out is on its way, another call sends nothing and waits for the same answer.
  ///
  /// The jobs of the features ([BeforeSignOut]) are sent first, and the request waits for them for a short time. It also
  /// waits for a "Sign out everywhere else" that is on its way, here or in another tab.
  Future<void> signOut() {
    final going = _signingOut;
    if (going != null) return going;
    final leaving = _signOut();
    _signingOut = leaving;
    void over() {
      if (identical(_signingOut, leaving)) _signingOut = null;
    }

    // `then`, not `whenComplete`: the failure is for the caller alone.
    unawaited(leaving.then((_) => over(), onError: (Object _) => over()));
    return leaving;
  }

  Future<void> _signOut() async {
    final sameSession = _epoch.mark();
    final unsaved = _jobs.lost;
    Future<void>? request;
    final wait = _wait = _jobs.send(
      ref.read(watchWindowProvider),
      onWindowGone: (more) {
        if (sameSession()) request = _sendSignOut({...unsaved, ...more})..ignore();
      },
    );
    if (wait != null) {
      unsaved.addAll(await wait.over);
      if (!ref.mounted) return;
    }
    if (request == null && sameSession() && _others.onItsWay) {
      // The answer to "Sign out everywhere else" brings a new cookie. After this request, it would sign the browser in
      // again. A window that goes away cannot wait.
      final gone = Completer<void>();
      final unwatch = ref.read(watchWindowProvider)(() {
        if (gone.isCompleted || !sameSession()) return;
        gone.complete();
        request = _sendSignOut(unsaved)..ignore();
      });
      await Future.any([_others.settled(), gone.future]);
      unwatch();
      if (!ref.mounted) return;
    }
    if (request == null && !sameSession()) {
      // The session ended by itself meanwhile, and a newer one is not to be ended.
      if (state is SignedOut) unsaved.forEach(_notSaved.add);
      return;
    }
    try {
      await (request ?? _sendSignOut(unsaved));
      if (sameSession()) _end();
    } on Object {
      // When the session ended meanwhile, the member is signed out, whatever this answer says.
      if (!sameSession()) return;
      _leaving = false;
      _notSaved.clear();
      rethrow;
    }
  }

  /// The request leaves in the moment of this call.
  Future<void> _sendSignOut(Set<NotSaved> unsaved) {
    final lost = {...unsaved, ..._jobs.stop()};
    lost.forEach(_notSaved.add);
    // This is known before the request goes: `session.ended` can come before the answer.
    _leaving = true;
    final cancel = CancelToken();
    final timer = Timer(patience, cancel.cancel);
    final request = sendAtOnce(ref, 'DELETE', '/api/v1/session', cancelToken: cancel);
    void over() {
      timer.cancel();
      if (identical(_signOutRequest, request)) _signOutRequest = null;
    }

    unawaited(request.then((_) => over(), onError: (Object _) => over()));
    return _signOutRequest = request;
  }

  /// Deletes the member's account with [send], and ends the session when it is done. A failure goes to the caller, and
  /// the member stays signed in.
  ///
  /// What the features still have to send goes first, as before a sign-out: the household keeps it.
  Future<void> deleteAccount(Future<void> Function() send) async {
    final sameSession = _epoch.mark();
    final wait = _wait = _jobs.send(ref.read(watchWindowProvider), onWindowGone: (_) {});
    if (wait != null) await wait.over;
    if (!ref.mounted || !sameSession()) return;
    // `session.ended` can come before the answer: see [ended].
    _deleting = true;
    final request = send();
    // A sign-in waits for it: the answer clears the cookie.
    final over = _signOutRequest = request.whenComplete(() => _signOutRequest = null)..ignore();
    try {
      await over;
      if (ref.mounted && sameSession()) _end(accountDeleted: true);
    } finally {
      if (ref.mounted && sameSession()) _deleting = false;
    }
  }

  /// `me.updated` of the live connection.
  void updated(Me me) {
    if (_held?.member.id == me.member.id) _found(me);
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
    if (_deleting) return _endedWhileDeleting();
    return _check ??= _checkSession().whenComplete(() => _check = null);
  }

  /// The session ended while the account is being deleted. Only the answer to that says why: a new password elsewhere
  /// ends the session too.
  Future<bool> _endedWhileDeleting() async {
    final sameSession = _epoch.mark();
    try {
      await _signOutRequest;
    } on Object {
      // [deleteAccount] hands the failure over.
    }
    if (!ref.mounted || !sameSession()) return false;
    return ended();
  }

  Future<bool> _checkSession() async {
    final sameSession = _epoch.mark();
    if (_others.onItsWay) await _others.settled();
    if (!ref.mounted || !sameSession()) return false;
    final cancel = CancelToken();
    final timer = Timer(patience, cancel.cancel);
    final (:me, :nobody) = await _ask(cancel);
    timer.cancel();
    if (!ref.mounted || !sameSession()) return false;
    if (nobody || (me != null && me.member.id != _held?.member.id)) {
      _end(takenOver: me != null);
      return false;
    }
    // Without an answer the window stays, and the next try of the live connection finds out.
    if (me != null) _found(me);
    return true;
  }

  /// A copy of the member arrived.
  void _found(Me me) {
    final held = _held;
    // Another member: another tab signed in. That is a new session, not a change of this one.
    if (held == null || held.member.id != me.member.id) return _start(me, keepPending: held == null);
    if (me.version < held.version) return _confirmFromOlder(me);
    _held = me;
    final before = ref.read(currentLanguageProvider);
    _show();
    final changed = held.member.language != me.member.language || held.member.timeFormat != me.member.timeFormat;
    // A change of the language on screen tells the queries by itself (`liveUpdates`).
    if (changed && before == ref.read(currentLanguageProvider)) _queries.languageChanged();
  }

  /// A copy that comes late is not shown. It can still prove that the server stored the pending language, when it is
  /// not from before the choice.
  void _confirmFromOlder(Me me) {
    final pending = _pending.read();
    if (pending == null || pending.member != me.member.id || !_confirms(me, pending)) return;
    if (pending.after case final after? when me.version <= after) return;
    _pending.clear();
    _show();
  }

  /// Whether a copy of the member shows that the server has [pending]. It does not while a save of another language is
  /// on its way, which can still change the account.
  bool _confirms(Me me, PendingLanguage pending) =>
      pending.language == me.member.language.toJson() && (_sending == null || _sending == pending.language);

  /// Shows the copy held, with the pending language on top. A copy that confirms it ends it.
  void _show() {
    var shown = _held!;
    final pending = _pending.read();
    if (pending != null && pending.member == shown.member.id) {
      if (_confirms(shown, pending)) {
        _pending.clear();
      } else {
        shown = _inLanguage(shown, pending.language);
      }
    }
    if (shown != state.me) state = SignedIn(shown, _epoch.number);
    ref.read(currentLanguageProvider.notifier).choose(shown.member.language.toJson());
  }

  /// Until the member chooses a time format, it follows the language.
  static Me _inLanguage(Me me, String code) => me.copyWith(
    member: me.member.copyWith(
      language: Language.fromJson(code),
      timeFormat: me.member.chosenTimeFormat ?? (code == 'en' ? TimeFormat.h12 : TimeFormat.h24),
    ),
  );

  /// [keepPending]: the app found a member who was signed in already. A language of theirs may still wait for its save.
  void _start(Me me, {bool keepPending = false}) {
    _jobs.stop();
    _forget(keepPending: keepPending);
    _notSaved.clear();
    _held = me;
    _show();
    _queries.sessionStarted();
    final pending = _pending.read();
    if (pending == null) return;
    if (pending.member != me.member.id) return _pending.clear();
    unawaited(_saveLanguage(pending.language));
  }

  /// Nobody is signed in any more. When another member has [takenOver] the browser, they are told nothing of what was on
  /// its way.
  void _end({bool takenOver = false, bool accountDeleted = false}) {
    final ended = SignedOut(
      onPurpose: _leaving || accountDeleted,
      afterFirstRun: state is NotSetUp,
      accountDeleted: accountDeleted,
    );
    final stopped = _jobs.stop();
    _forget();
    if (takenOver) {
      _notSaved.clear();
    } else {
      stopped.forEach(_notSaved.add);
    }
    if (!takenOver) _record.endSession();
    state = ended;
  }

  /// Nothing of the session before reaches the next one.
  void _forget({bool keepPending = false}) {
    _epoch.next();
    _held = null;
    if (!keepPending) _pending.clear();
    _leaving = false;
    _deleting = false;
    _signingOut = null;
    _wait?.stop();
    _wait = null;
    _sending = null;
    _sendAgain = false;
    _reading?.cancel();
    _reading = null;
    _readAt = _elapsed;
    _queries.sessionEnded();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }
}

/// The member who is signed in, with their household. Null when nobody is.
@Riverpod(keepAlive: true)
Me? me(Ref ref) => ref.watch(sessionProvider).me;

/// The number of the session of the member who is signed in, or null. A kept provider with anything of a member in it
/// watches this, and so starts empty in each session.
@Riverpod(keepAlive: true)
int? sessionNumber(Ref ref) =>
    ref.watch(sessionProvider.select((session) => session is SignedIn ? session.epoch : null));
