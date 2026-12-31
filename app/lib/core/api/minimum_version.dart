import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../server/app_version.dart';
import '../server/server_health.dart';
import '../server/server_origin.dart';

part 'minimum_version.g.dart';

/// Compares the version of this app with the oldest one that the server works with, each time that the server says it
/// ([ServerHealth]). `HomeganizrApp` starts it, and with it the question to the server. Nothing waits for it. Without an
/// answer nothing happens: the server refuses the requests of an app that is too old all the same.
@Riverpod(keepAlive: true)
void minimumVersion(Ref ref) {
  final origin = ref.watch(serverOriginProvider);
  final own = ref.watch(appVersionProvider);
  ref.listen(serverHealthProvider, (_, health) {
    if (origin == null || own == null || health == null) return;
    final needed = health.minimumAppVersion;
    if (isOlder(own, needed)) ref.read(tooOldProvider.notifier).found(origin, needed);
  });
}
