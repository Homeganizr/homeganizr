import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/api.dart';
import '../api/gen/homeganizr_api.dart';
import '../api/server_message.dart';
import '../device/device.dart';
import '../household/today.dart';
import '../l10n/language.dart';
import '../live/live_event.dart';
import '../report_error.dart';
import 'answer.dart';
import 'query_hub.dart';

export '../live/live_event.dart';
export 'answer.dart';

/// Something that a feature reads from the server and shows.
///
/// ```dart
/// @riverpod
/// class TaskLists extends _$TaskLists with Query<TaskList> {
///   @override
///   Answer<TaskList> build() => query(rereadOn: {LiveEvent.tasks, LiveEvent.places});
///
///   @override
///   Future<TaskList> read(HomeganizrApi api, CancelToken cancel) => api.tasks.listTasks(cancelToken: cancel);
/// }
/// ```
///
/// The last answer stays while a new read is on its way. A newer read always wins over an older one. The query reads
/// again after the live events that it names, after each new live connection and when the window comes back to the front.
/// What is not on screen is only marked, and reads again when it is shown. At the end of the session the answer goes.
mixin Query<T extends Object> on AnyNotifier<Answer<T>, Answer<T>> implements QueryEntry {
  /// The pauses before a read that failed is tried again by itself. A refusal (4xx) is never tried again.
  static const retryPauses = [Duration(seconds: 1), Duration(seconds: 2)];

  /// The pauses between reads when the household's day has turned and the server still answers with the old one.
  static const dayPauses = [Duration(seconds: 15), Duration(minutes: 1), Duration(minutes: 2), Duration(minutes: 5)];

  @override
  Set<LiveEvent> rereadOn = const {};
  @override
  bool needsSession = true;
  @override
  bool followsLanguage = false;
  Duration _staleAfter = Duration.zero;
  String Function(T data)? _dayOf;

  /// The read on its way, or 0. An answer to any other read is too late.
  int _current = 0;
  CancelToken? _cancel;
  Timer? _pause;
  Timer? _dayPause;
  int _dayTries = 0;
  bool _outdated = true;
  Duration _readAt = Duration.zero;

  /// Sends the request. Use nothing but the arguments of `build` for it.
  @visibleForOverriding
  Future<T> read(HomeganizrApi api, CancelToken cancel);

  /// Call this in `build`, and nothing else.
  ///
  /// - [rereadOn]: the live events after which the answer is out of date.
  /// - [staleAfter]: an answer younger than this is not read again only because the screen or the window is shown again.
  /// - [followsLanguage]: the answer holds sentences that the server made, so a new language or time format reads again.
  /// - [needsSession]: false for what anybody may read. It then outlives the session.
  /// - [dayOf]: the household's day in the answer. The query then also reads again when that day turns.
  @protected
  Answer<T> query({
    Set<LiveEvent> rereadOn = const {},
    Duration staleAfter = Duration.zero,
    bool followsLanguage = false,
    bool needsSession = true,
    String Function(T data)? dayOf,
  }) {
    this.rereadOn = rereadOn;
    this.followsLanguage = followsLanguage;
    this.needsSession = needsSession;
    _staleAfter = staleAfter;
    _dayOf = dayOf;
    _outdated = true;
    _dayTries = 0;
    final hub = ref.watch(queryHubProvider)..add(this);
    ref.onDispose(() {
      hub.remove(this);
      _giveUp();
      _dayPause?.cancel();
    });
    // Shown again: the state may not change while widgets are being built.
    ref.onResume(() => scheduleMicrotask(shown));
    ref.onAddListener(() => scheduleMicrotask(() => _outdated ? shown() : null));
    if (dayOf != null) {
      ref.listen(householdDayProvider, (before, day) {
        if (before == null || day == null) return;
        _dayTries = 0;
        outdated();
      });
    }
    if (needsSession && !hub.signedIn) return Answer<T>();
    // After build: the state cannot be read before.
    scheduleMicrotask(shown);
    return Answer<T>(reading: true);
  }

  /// For a "Try again" key. It does nothing while a read is on its way.
  void tryAgain() {
    if (_current == 0) _start();
  }

  /// Reads again after a write of this window, whatever its outcome.
  void reread() => outdated();

  /// Puts in an answer that a write brought back. A read on its way is given up, because it can be older; [then] reads
  /// once more after it. When nobody is signed in any more, it stores nothing.
  void put(T data, {bool then = true}) {
    if (!ref.mounted || (needsSession && !ref.read(queryHubProvider).signedIn)) return;
    _giveUp();
    _outdated = false;
    _readAt = _time.elapsed();
    state = Answer<T>(data: data, readNumber: ref.read(queryHubProvider).startRead());
    if (then) outdated();
  }

  @override
  bool get refused => state.data == null && _isRefusal(state.failure);

  @override
  void outdated() {
    if (!ref.mounted) return;
    _outdated = true;
    if (!ref.isPaused) return _start();
    if (_current == 0) return;
    _giveUp();
    _show(reading: false);
  }

  @override
  void shown() {
    if (!ref.mounted || ref.isPaused || _current != 0) return;
    if (_outdated || _time.elapsed() - _readAt >= _staleAfter) _start();
  }

  @override
  void drop() {
    if (!ref.mounted) return;
    _giveUp();
    _dayPause?.cancel();
    _outdated = true;
    state = Answer<T>();
  }

  DeviceTime get _time => ref.read(deviceTimeProvider);

  void _giveUp() {
    _current = 0;
    _pause?.cancel();
    _cancel?.cancel();
    _cancel = null;
  }

  void _start() {
    final hub = ref.read(queryHubProvider);
    if (needsSession && !hub.signedIn) return;
    _giveUp();
    _dayPause?.cancel();
    _outdated = false;
    _show(reading: true);
    unawaited(_try(hub.startRead(), 0));
  }

  Future<void> _try(int number, int failures) async {
    _current = number;
    final cancel = _cancel = CancelToken();
    final language = ref.read(currentLanguageProvider);
    try {
      final data = await read(ref.read(apiProvider), cancel);
      if (!ref.mounted || _current != number) return;
      _giveUp();
      _readAt = _time.elapsed();
      state = Answer<T>(data: data, readNumber: number);
    } on Object catch (error) {
      if (!ref.mounted || _current != number) return;
      if (!_isRefusal(error) && failures < retryPauses.length) {
        // A new number: the next try is a read of its own, and what it brings is as fresh as its start.
        _pause = Timer(
          retryPauses[failures],
          () => unawaited(_try(ref.read(queryHubProvider).startRead(), failures + 1)),
        );
        return;
      }
      if (!_isRefusal(error)) reportError(error, 'query');
      _giveUp();
      state = Answer<T>(data: state.data, readNumber: state.readNumber, failure: error, failedIn: language);
    }
    _watchDay();
  }

  void _show({required bool reading}) => state = Answer<T>(
    data: state.data,
    readNumber: state.readNumber,
    failure: state.failure,
    failedIn: state.failedIn,
    reading: reading,
  );

  /// The server may need a moment after midnight. Ask a few times more while its day is behind.
  void _watchDay() {
    final dayOf = _dayOf;
    final day = ref.read(householdDayProvider);
    if (dayOf == null) return;
    if (day == null) {
      // The device does not know the household's time zone. Only the server can tell that the day has turned.
      _dayPause = Timer(const Duration(minutes: 1), outdated);
      return;
    }
    final data = state.data;
    if (data == null || dayOf(data).compareTo(day) >= 0) {
      _dayTries = 0;
      return;
    }
    if (_dayTries >= dayPauses.length) return;
    _dayPause = Timer(dayPauses[_dayTries++], outdated);
  }
}

bool _isRefusal(Object? error) => switch (error) {
  ServerMessage(:final status) || UnexpectedAnswer(:final status) => status >= 400 && status < 500,
  _ => false,
};
