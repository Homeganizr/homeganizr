import 'package:homeganizr/core/device/time_zones.dart';

/// A device in the zone that the test names.
class DeviceZones extends DeviceTimeZones {
  const DeviceZones(this._reported, [this._listed = const ['Asia/Tokyo', 'Europe/Kyiv', 'Europe/Paris']]);

  final String _reported;
  final List<String>? _listed;

  @override
  String reported() => _reported;
  @override
  List<String>? listed() => _listed;
}
