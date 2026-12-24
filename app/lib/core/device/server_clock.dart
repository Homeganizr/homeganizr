import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'device.dart';

part 'server_clock.g.dart';

/// The time on the server, from the `Date` of its answers, so that a wrong clock on the device does no harm. Before the
/// first answer it is the device's own time.
class ServerClock {
  ServerClock(this._device);

  final DeviceTime _device;
  (DateTime, Duration)? _heard;

  /// Told after each answer. The household's day sets it.
  void Function()? onHeard;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static final _shape = RegExp(r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$');

  /// Takes the `Date` header of an answer, such as "Thu, 24 Dec 2026 00:43:25 GMT". Another shape changes nothing.
  void hear(String? date) {
    final match = _shape.firstMatch(date ?? '');
    final month = _months.indexOf(match?[2] ?? '') + 1;
    if (match == null || month == 0) return;
    int part(int index) => int.parse(match[index]!);
    _heard = (DateTime.utc(part(3), month, part(1), part(4), part(5), part(6)), _device.elapsed());
    onHeard?.call();
  }

  DateTime now() => switch (_heard) {
    (final time, final at) => time.add(_device.elapsed() - at),
    null => _device.now().toUtc(),
  };
}

@Riverpod(keepAlive: true)
ServerClock serverClock(Ref ref) => ServerClock(ref.watch(deviceTimeProvider));
