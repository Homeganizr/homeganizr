import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/window.dart';
import 'not_saved.dart';

part 'before_sign_out.g.dart';

/// What a feature has to send before the session ends: counts, pictures.
abstract class BeforeSignOut {
  /// What the sign-in screen says when some of it was possibly not saved. Null: it says nothing.
  NotSaved? get kind;

  /// Sends what waits, at once. The answer is false when something was not saved. Null: nothing waits and nothing is on
  /// its way. It is asked again until it gives null, so what the member adds during the wait is waited for too.
  Future<bool>? send();

  /// Something was not saved earlier, and the member has not been told.
  bool get lost => false;

  /// Gives up what is still on its way, so that nothing of it is sent after the session. Answers whether there was any.
  /// Leave it out for what may finish by itself.
  bool stop() => false;
}

/// The jobs of all features.
class SignOutJobs {
  /// The longest that a sign-out waits for all jobs together. One press always ends the session, also behind a request
  /// that never gets its answer.
  static const longestWait = Duration(seconds: 3);

  final _jobs = <BeforeSignOut>{};

  /// Adds a job, until the function that it returns is called.
  void Function() add(BeforeSignOut job) {
    _jobs.add(job);
    return () => _jobs.remove(job);
  }

  Set<NotSaved> get lost => {
    for (final job in _jobs)
      if (job.lost) ?job.kind,
  };

  /// Gives up what can be given up. Answers the kinds of what there was.
  Set<NotSaved> stop() => {
    for (final job in _jobs.toList())
      if (job.stop()) ?job.kind,
  };

  /// Sends what waits. Null when there is nothing to wait for.
  SignOutWait? send(WatchWindow watchWindow, {required void Function(Set<NotSaved> unsaved) onWindowGone}) {
    final first = _send();
    return first.isEmpty ? null : SignOutWait._(this, first, watchWindow, onWindowGone);
  }

  Map<BeforeSignOut, Future<bool>> _send() => {for (final job in _jobs.toList()) job: ?job.send()};
}

/// The wait of one sign-out for its jobs.
class SignOutWait {
  SignOutWait._(this._jobs, Map<BeforeSignOut, Future<bool>> first, WatchWindow watchWindow, this._onWindowGone) {
    _timer = Timer(SignOutJobs.longestWait, _cutShort);
    _unwatch = watchWindow(() {
      if (_over.isCompleted) return;
      _cutShort();
      _onWindowGone(_unsaved);
    });
    unawaited(_follow(first));
  }

  final SignOutJobs _jobs;
  final void Function(Set<NotSaved> unsaved) _onWindowGone;
  final _unsaved = <NotSaved>{};
  final _waiting = <BeforeSignOut>{};
  final _over = Completer<Set<NotSaved>>();
  late final Timer _timer;
  late final void Function() _unwatch;

  /// What was possibly not saved, when the wait is over.
  Future<Set<NotSaved>> get over => _over.future;

  Future<void> _follow(Map<BeforeSignOut, Future<bool>> round) async {
    while (round.isNotEmpty && !_over.isCompleted) {
      _waiting.addAll(round.keys);
      await Future.wait([
        for (final MapEntry(key: job, value: answer) in round.entries)
          answer.then((saved) => saved, onError: (Object _) => false).then((saved) {
            _waiting.remove(job);
            if (job.kind case final kind? when !saved) _unsaved.add(kind);
          }),
      ]);
      if (_over.isCompleted) return;
      round = _jobs._send();
    }
    _end();
  }

  /// No more time: what is new still goes, and what has no answer yet is possibly not saved.
  void _cutShort() {
    for (final MapEntry(key: job, value: answer) in _jobs._send().entries) {
      answer.ignore();
      _waiting.add(job);
    }
    stop();
  }

  /// The session ended by itself: there is nothing left to wait for.
  void stop() {
    _unsaved.addAll(_waiting.map((job) => job.kind).nonNulls);
    _end();
  }

  void _end() {
    if (_over.isCompleted) return;
    _timer.cancel();
    _unwatch();
    _over.complete(_unsaved);
  }
}

@Riverpod(keepAlive: true)
SignOutJobs signOutJobs(Ref ref) => SignOutJobs();
