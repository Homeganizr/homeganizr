import 'package:flutter/foundation.dart';

/// The one place for an error that nobody expected. It writes to the console in a debug run, and does nothing in a
/// release.
///
/// It names the kind of the error only. The text of an error can repeat what a member wrote or what the server sent.
void reportError(Object error, String where) {
  if (kDebugMode) debugPrint('[$where] ${error.runtimeType}');
}
