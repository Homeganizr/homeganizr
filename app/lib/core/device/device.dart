import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'device_other.dart' if (dart.library.js_interop) 'device_web.dart' as device;

part 'device.g.dart';

/// The small values that this device remembers. Never a token, never what a member wrote.
class DeviceStorage {
  const DeviceStorage();
  String? read(String key) => device.readStored(key);
  void write(String key, String value) => device.writeStored(key, value);
}

/// The time on this device. Everything in core/ reads the time here, so that a test can move it.
class DeviceTime {
  DeviceTime();
  final _running = Stopwatch()..start();

  DateTime now() => DateTime.now();

  /// The time since the app started. A change of the device's clock does not move it.
  Duration elapsed() => _running.elapsed;
}

/// The names of the time zones that the device knows ("Europe/Paris"). Empty when it has no such list.
List<String> deviceTimeZones() => device.timeZoneNames();

/// How far a time zone is ahead of UTC at a moment, or null when the device does not know the zone.
typedef ZoneOffset = Duration? Function(String timeZone, DateTime at);

@Riverpod(keepAlive: true)
DeviceStorage deviceStorage(Ref ref) => const DeviceStorage();

@Riverpod(keepAlive: true)
DeviceTime deviceTime(Ref ref) => DeviceTime();

/// Loads the page again, with the app that the server has now. Null on a device that cannot.
@Riverpod(keepAlive: true)
void Function()? reloadPage(Ref ref) => device.reloadPage;

/// What the route that the app opens on carried before a reload. Flutter gives the router the address only: without this,
/// the `extra` of the route would be lost.
@Riverpod(keepAlive: true)
Object? openedWith(Ref ref) => device.readRouteExtra();

@Riverpod(keepAlive: true)
ZoneOffset zoneOffset(Ref ref) => device.zoneOffset;
