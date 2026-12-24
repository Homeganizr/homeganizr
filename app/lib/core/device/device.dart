import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'device_other.dart' if (dart.library.js_interop) 'device_web.dart' as device;
import 'time_zones_other.dart' if (dart.library.js_interop) 'time_zones_web.dart' as zones;

part 'device.g.dart';

/// The small values that this device remembers. Never a token, never what a member wrote.
class DeviceStorage {
  const DeviceStorage();
  String? read(String key) => device.readStored(key);
  void write(String key, String value) => device.writeStored(key, value);
  void remove(String key) => device.removeStored(key);

  /// Tells of each change that another tab makes, until the function that it returns is called.
  void Function() watch(String key, void Function(String? value) changed) => device.watchStored(key, changed);
}

/// The time on this device. Everything in core/ reads the time here, so that a test can move it.
class DeviceTime {
  DeviceTime();
  final _running = Stopwatch()..start();

  DateTime now() => DateTime.now();

  /// The time since the app started. A change of the device's clock does not move it.
  Duration elapsed() => _running.elapsed + _slept;

  Duration _slept = Duration.zero;
  (DateTime, Duration)? _left;

  /// The app leaves the front. Until [back], the running time may stand still, as it does while a phone sleeps.
  void away() => _left ??= (now(), elapsed());

  /// The app is at the front again. The device's clock tells how long it slept.
  void back() {
    final left = _left;
    if (left == null) return;
    _left = null;
    final missing = now().difference(left.$1) - (elapsed() - left.$2);
    if (missing > Duration.zero) _slept += missing;
  }
}

/// How far a time zone is ahead of UTC at a moment, or null when the device does not know the zone.
typedef ZoneOffset = Duration? Function(String timeZone, DateTime at);

@Riverpod(keepAlive: true)
DeviceStorage deviceStorage(Ref ref) => const DeviceStorage();

@Riverpod(keepAlive: true)
DeviceTime deviceTime(Ref ref) => DeviceTime();

/// What the route that the app opens on carried before a reload. Flutter gives the router the address only: without this,
/// the `extra` of the route would be lost.
@Riverpod(keepAlive: true)
Object? openedWith(Ref ref) => device.readRouteExtra();

@Riverpod(keepAlive: true)
ZoneOffset zoneOffset(Ref ref) => zones.zoneOffset;
