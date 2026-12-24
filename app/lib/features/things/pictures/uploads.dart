import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/session/session_epoch.dart';
import '../../../shell/sign_out.dart';
import 'picture_device.dart';
import 'pictures.dart';
import 'session_end.dart';

part 'uploads.g.dart';

/// One picture on its way, from the press that started it to the server's answer.
class Upload {
  Upload._(this._end);

  final void Function(Upload upload) _end;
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

/// The pictures on their way. They belong to the session: when it ends, by whatever road, every send stops, and none
/// starts under it.
///
/// For a sign-out: wait for [settle], for as long as there is patience; then call [stopAll], also when nothing was on
/// its way; then send the request. On the sign-in screen, [lost] says whether to tell that a picture may not have been
/// saved. A picture that failed during the wait makes [settle] answer false, and is the caller's to tell.
class Uploads {
  Uploads(this._ref);

  final Ref _ref;
  final _flying = <Upload>{};
  bool _closed = false;
  bool _gaveUp = false;
  int? _lostBefore;

  /// Whether a picture is on its way.
  bool get any => _flying.isNotEmpty;

  /// Starts to count a picture as on its way. Call it at the press, before the first `await`. While the session is being
  /// ended, the upload is stopped from the start.
  Upload start() {
    final upload = Upload._(_ended);
    if (_closed && _ref.read(signOutProvider) == SignOutState.leaving) {
      _gaveUp = true;
      return upload
        ..cancel.cancel()
        ..end(saved: false);
    }
    // The sign-out that closed it has failed: the member is still here.
    _closed = _gaveUp = false;
    _flying.add(upload);
    _ref.read(pictureDeviceProvider).askBeforeLeaving(true);
    return upload;
  }

  void _ended(Upload upload) {
    if (_flying.remove(upload) && _flying.isEmpty) _ref.read(pictureDeviceProvider).askBeforeLeaving(false);
  }

  /// Waits for what is on its way, and for what starts meanwhile. False when one of them was not saved.
  Future<bool> settle() async {
    var saved = true;
    while (any) {
      for (final done in await Future.wait([for (final upload in _flying) upload._done.future])) {
        saved = saved && done;
      }
    }
    return saved;
  }

  /// Gives up what is on its way, before the session ends. Until the sign-out has failed, nothing new is sent.
  void stopAll() {
    _closed = true;
    _gaveUp = any;
    _stop();
  }

  void _stop() {
    for (final upload in _flying.toList()) {
      upload
        ..cancel.cancel()
        ..end(saved: false);
    }
  }

  void _sessionEnded() {
    if (any || _gaveUp) _lostBefore = _ref.read(sessionEpochProvider).number;
    _closed = _gaveUp = false;
    _stop();
  }

  /// Whether a picture was given up with the session that ended last. The next session changes it back.
  bool get lost => _lostBefore == _ref.read(sessionEpochProvider).number;
}

@Riverpod(keepAlive: true)
Uploads uploads(Ref ref) {
  final uploads = Uploads(ref);
  atSessionEnd(ref, uploads._sessionEnded);
  return uploads;
}

/// Sends the picture that the form of a new item held, once the item is saved. [upload] is from the press on "Save", so
/// that signing out waits for the item and then for its picture.
// WAITS for "How a write and a form are built" in app/README.md.
Future<void> sendItemPicture(
  Uploads uploads, {
  required Upload upload,
  required String itemId,
  required PickedPicture picture,
}) => throw UnimplementedError();
