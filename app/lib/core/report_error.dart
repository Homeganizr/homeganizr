import 'package:flutter/foundation.dart';

/// The one place for an error that nobody expected. It writes to the console in a debug run, and does nothing in a
/// release.
///
/// It names the kind of the error only, and where the code was. The text of an error can repeat what a member wrote or
/// what the server sent. Flutter's own complaints about a layout do not, so their first line is written.
void reportError(Object error, String where, [StackTrace? stack]) {
  if (!kDebugMode) return;
  final summary = error is FlutterError ? error.diagnostics.whereType<ErrorSummary>().firstOrNull : null;
  debugPrint('[$where] ${summary?.toDescription() ?? error.runtimeType}');
  if (stack != null) debugPrintStack(stackTrace: stack);
}

/// Sends every error that nothing else caught to [reportError]. Call it once, at the start.
void reportUncaughtErrors() {
  FlutterError.onError = (details) => reportError(details.exception, details.library ?? 'flutter', details.stack);
  PlatformDispatcher.instance.onError = (error, stack) {
    reportError(error, 'uncaught', stack);
    return true;
  };
}
