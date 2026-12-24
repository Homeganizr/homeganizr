import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/query/write.dart';
import '../../../core/session/session.dart';
import '../../../core/session/session_epoch.dart';

part 'unsent.g.dart';

enum PictureChange { send, remove }

/// A picture change that failed after the member had left the screen it was made on.
@immutable
class UnsentPicture {
  const UnsentPicture(this.what, {required this.name, required this.refused});

  final PictureChange what;

  /// What is pictured.
  final String name;
  final Refused<Object?> refused;
}

/// What the note at the top of every screen says. It belongs to the session: the next member is told nothing of it.
@Riverpod(keepAlive: true)
class Unsent extends _$Unsent {
  @override
  UnsentPicture? build() {
    ref.watch(sessionProvider.select((session) => session is SignedIn ? session.epoch : null));
    return null;
  }

  /// Take it when a change starts, and call it if the change fails with nobody left to say it to.
  void Function(UnsentPicture unsent) reporter() {
    final sameSession = ref.read(sessionEpochProvider).mark();
    return (unsent) {
      if (ref.mounted && sameSession()) state = unsent;
    };
  }

  void dismiss() => state = null;
}
