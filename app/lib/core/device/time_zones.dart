import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../format/fold.dart';

import 'time_zones_other.dart' if (dart.library.js_interop) 'time_zones_web.dart' as device;

part 'time_zones.g.dart';

/// What the device knows about time zones, by their IANA names.
class DeviceTimeZones {
  const DeviceTimeZones();

  /// The zone that the device says it is in, exactly as it names it: possibly by an old name. UTC when it does not say.
  String reported() => device.reportedTimeZone() ?? _utc;

  /// Every zone that the device can name, or null when it has no list.
  List<String>? listed() => device.listedTimeZones();

  /// The zone that the device is in, under its current name.
  String current() => currentZoneName(reported());

  /// The zones to choose from, each once and under its current name. [chosen] and UTC are always there.
  List<String> choices(String chosen) => {
    for (final zone in [...listed() ?? _commonZones, _utc, chosen]) currentZoneName(zone),
  }.toList()..sort();
}

@Riverpod(keepAlive: true)
DeviceTimeZones deviceTimeZones(Ref ref) => const DeviceTimeZones();

/// The current name of a zone: an old name becomes the new one, any other is kept.
String currentZoneName(String zone) => _currentNames[zone] ?? zone;

/// The city of a zone, short enough for one line: "America/Argentina/Buenos_Aires" is "Buenos Aires". A name without a
/// slash, such as "UTC", stays as it is.
String zoneCity(String zone) => zone.split('/').last.replaceAll('_', ' ');

/// Whether a zone's name holds what was typed in a search. Capitals and accents do not matter, and a space stands for
/// the "_" of the name.
bool zoneMatches(String name, String typed) => _searched(name).contains(_searched(typed).trim());

String _searched(String text) => fold(text).replaceAll('_', ' ');

const _utc = 'UTC';

/// Old IANA names that devices still report, and the current name of each: only the changes that people notice. The
/// server knows all of these names.
const _currentNames = {
  'Europe/Kiev': 'Europe/Kyiv',
  'Asia/Calcutta': 'Asia/Kolkata',
  'Asia/Saigon': 'Asia/Ho_Chi_Minh',
  'Asia/Rangoon': 'Asia/Yangon',
  'Asia/Katmandu': 'Asia/Kathmandu',
  'Asia/Dacca': 'Asia/Dhaka',
  'Asia/Thimbu': 'Asia/Thimphu',
  'Asia/Ulan_Bator': 'Asia/Ulaanbaatar',
  'Asia/Macao': 'Asia/Macau',
  'Asia/Istanbul': 'Europe/Istanbul',
  'Atlantic/Faeroe': 'Atlantic/Faroe',
  'Africa/Asmera': 'Africa/Asmara',
  'America/Godthab': 'America/Nuuk',
  'America/Buenos_Aires': 'America/Argentina/Buenos_Aires',
  'America/Catamarca': 'America/Argentina/Catamarca',
  'America/Cordoba': 'America/Argentina/Cordoba',
  'America/Jujuy': 'America/Argentina/Jujuy',
  'America/Mendoza': 'America/Argentina/Mendoza',
  'America/Indianapolis': 'America/Indiana/Indianapolis',
  'America/Louisville': 'America/Kentucky/Louisville',
  'America/Montreal': 'America/Toronto',
  'Pacific/Truk': 'Pacific/Chuuk',
  'Pacific/Ponape': 'Pacific/Pohnpei',
  'Pacific/Samoa': 'Pacific/Pago_Pago',
  'Europe/Belfast': 'Europe/London',
  'US/Eastern': 'America/New_York',
  'US/Central': 'America/Chicago',
  'US/Mountain': 'America/Denver',
  'US/Pacific': 'America/Los_Angeles',
  'Etc/UTC': _utc,
  'Etc/GMT': _utc,
  'Etc/Universal': _utc,
  'Etc/Zulu': _utc,
  'GMT': _utc,
  'UCT': _utc,
  'Zulu': _utc,
};

/// For a device without a list.
const _commonZones = [
  'Africa/Cairo',
  'Africa/Johannesburg',
  'Africa/Lagos',
  'America/Argentina/Buenos_Aires',
  'America/Bogota',
  'America/Chicago',
  'America/Denver',
  'America/Los_Angeles',
  'America/Mexico_City',
  'America/New_York',
  'America/Sao_Paulo',
  'America/Toronto',
  'Asia/Dubai',
  'Asia/Kolkata',
  'Asia/Shanghai',
  'Asia/Tokyo',
  'Australia/Sydney',
  'Europe/Berlin',
  'Europe/London',
  'Europe/Madrid',
  'Europe/Paris',
  'Pacific/Auckland',
];
