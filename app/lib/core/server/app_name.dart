import 'package:flutter/foundation.dart';

import '../build_flags.dart';

/// How the app on a phone names itself to the server, in `User-Agent`: "Homeganizr/v1.2.0 (iPhone)". Devices shows it as
/// "Homeganizr app on iOS".
String appName([PlatformDispatcher? device]) =>
    'Homeganizr/$buildVersion (${_model(device ?? PlatformDispatcher.instance)})';

String _model(PlatformDispatcher device) {
  if (defaultTargetPlatform != TargetPlatform.iOS) return 'Android';
  // The screen, not the window: a window of an iPad can be as narrow as a phone. The largest iPhone is 440 wide, the
  // smallest iPad 744.
  final screen = device.displays.firstOrNull;
  return screen != null && screen.size.shortestSide / screen.devicePixelRatio >= 600 ? 'iPad' : 'iPhone';
}
