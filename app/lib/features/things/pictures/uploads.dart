import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/session/before_sign_out.dart';
import '../../../core/session/not_saved.dart';
import '../../../core/session/session.dart';
import '../../../core/session/session_epoch.dart';
import 'picture_device.dart';

part 'uploads.g.dart';

/// One picture on its way, from the press that started it to the server's answer.
class Upload {
  Upload._(this._end, this.sameSession);

  final void Function(Upload upload) _end;

  /// Whether the session in which it started is still there.
  final bool Function() sameSession;
  final _done = Completer<bool>();

  /// Give it to the request. It is cancelled when the upload is given up.
  final cancel = CancelToken();

  /// Given up: send nothing any more.
  bool get stopped => cancel.isCancelled;

  /// The server answered, or nothing more will be sent. Later calls do nothing.
  void end({required bool saved}) {
    if (_done.isCompleted) return;
    _done.complete(saved);
    _end(this);
  }
}

/// The pictures on their way. A sign-out waits for them for a short time and then gives them up. A session that ends by
/// another road gives them up at once.
class Uploads extends BeforeSignOut {
  Uploads(this._ref);

  final Ref _ref;
  final _flying = <Upload>{};

  /// Whether a picture is on its way.
  bool get any => _flying.isNotEmpty;

  /// Starts to count a picture as on its way. Call it at the press, before the first `await`. While the session is being
  /// ended, the upload is stopped from the start, and the sign-in screen says so.
  Upload start() {
    final upload = Upload._(_ended, _ref.read(sessionEpochProvider).mark());
    if (_ref.read(sessionProvider.notifier).isSigningOut) {
      _ref.read(notSavedProvider.notifier).add(kind);
      return upload
        ..cancel.cancel()
        ..end(saved: false);
    }
    _flying.add(upload);
    _ref.read(pictureDeviceProvider).askBeforeLeaving(true);
    return upload;
  }

  void _ended(Upload upload) {
    if (_flying.remove(upload) && _flying.isEmpty) _ref.read(pictureDeviceProvider).askBeforeLeaving(false);
  }

  @override
  NotSaved get kind => NotSaved.picture;

  /// They are on their way already: there is only their end to wait for.
  @override
  Future<bool>? send() {
    if (!any) return null;
    return Future.wait([for (final upload in _flying) upload._done.future]).then((saved) => saved.every((one) => one));
  }

  /// A failure is said where it happens, or by the note at the top of every screen.
  @override
  bool get lost => false;

  @override
  bool stop() {
    final flying = _flying.toList();
    for (final upload in flying) {
      upload
        ..cancel.cancel()
        ..end(saved: false);
    }
    return flying.isNotEmpty;
  }
}

@Riverpod(keepAlive: true)
Uploads uploads(Ref ref) {
  final uploads = Uploads(ref);
  ref.onDispose(ref.read(signOutJobsProvider).add(uploads));
  return uploads;
}
