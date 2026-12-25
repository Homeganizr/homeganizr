import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../server/app_version.dart';
import '../server/server_origin.dart';
import 'api.dart';

part 'minimum_version.g.dart';

/// Asks the server once which versions of the app it works with: at the start, and after each change of server.
/// `HomeganizrApp` starts it, and nothing waits for it. Without an answer nothing happens: the server refuses the
/// requests of an app that is too old all the same.
@Riverpod(keepAlive: true)
void minimumVersion(Ref ref) {
  final origin = ref.watch(serverOriginProvider);
  final own = ref.watch(appVersionProvider);
  if (origin == null || own == null) return;
  Future<void> ask() async {
    if (!ref.mounted) return;
    try {
      final needed = (await ref.read(apiProvider).system.getHealth()).minimumAppVersion;
      if (ref.mounted && isOlder(own, needed)) ref.read(tooOldProvider.notifier).found(origin, needed);
    } on Object {
      // The server is away, or it is no server of ours. The session says so.
    }
  }

  scheduleMicrotask(() => unawaited(ask()));
}
