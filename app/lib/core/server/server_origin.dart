import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../session/session_epoch.dart';
import 'server_check.dart';
import 'server_check_other.dart' if (dart.library.js_interop) 'server_check_web.dart' as platform;
import 'server_record.dart';

part 'server_origin.g.dart';

/// What a phone keeps of its server. `main` puts the stored one here. In a browser it stays empty.
@Riverpod(keepAlive: true)
ServerRecord serverRecord(Ref ref) => ServerRecord();

/// Where the server is, such as `https://home.example.org`. In a browser it is the page's own origin. On a phone it is
/// the address that the member gave, or null before that: the app then shows only the screen that asks for it, so every
/// other screen may take it as given.
///
/// Watch it. After a change, everything that was read from the server before is gone.
@Riverpod(keepAlive: true)
String? serverOrigin(Ref ref) {
  if (kIsWeb) return Uri.base.origin;
  final record = ref.watch(serverRecordProvider);
  record.onMoved = () {
    // At once, not at the next frame: what waits to be sent was meant for the server before.
    ref.read(sessionEpochProvider).next();
    ref.invalidateSelf();
  };
  ref.onDispose(() => record.onMoved = null);
  return record.origin;
}

@Riverpod(keepAlive: true)
CheckServer serverCheck(Ref ref) => platform.checkServer;
