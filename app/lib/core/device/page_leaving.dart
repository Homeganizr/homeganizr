import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'page_leaving_other.dart' if (dart.library.js_interop) 'page_leaving_web.dart' as device;

part 'page_leaving.g.dart';

/// Calls `leaving` each time the window is hidden or closes, until the function that it returns is called. There may be
/// no later: what must reach the server goes now, marked `outlivesPage`. The window may come back too.
typedef WatchPageLeaving = void Function() Function(void Function() leaving);

@Riverpod(keepAlive: true)
WatchPageLeaving pageLeaving(Ref ref) => device.watchPageLeaving;
