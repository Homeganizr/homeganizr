import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/time_zones.dart';

import 'device_zones.dart';

void main() {
  test('a device that reports an old name is in the zone of the current name', () {
    const device = DeviceZones('Asia/Calcutta');
    expect(device.reported(), 'Asia/Calcutta');
    expect(device.current(), 'Asia/Kolkata');
  });

  test('each zone is there once, under its current name', () {
    const device = DeviceZones('Europe/Kiev', ['Europe/Kiev', 'Europe/Kyiv', 'Asia/Calcutta']);
    expect(device.choices('Europe/Kiev'), ['Asia/Kolkata', 'Europe/Kyiv', 'UTC']);
  });

  test('the chosen zone and UTC are always there, also when the device has no list', () {
    expect(const DeviceZones('UTC', ['Asia/Tokyo']).choices('Mars/Olympus_Mons'), [
      'Asia/Tokyo',
      'Mars/Olympus_Mons',
      'UTC',
    ]);
    expect(const DeviceZones('UTC', null).choices('Mars/Olympus_Mons'), containsAll(['Mars/Olympus_Mons', 'UTC']));
  });

  for (final (zone, city) in [
    ('Europe/Paris', 'Paris'),
    ('America/Argentina/Buenos_Aires', 'Buenos Aires'),
    ('America/Port-au-Prince', 'Port-au-Prince'),
    ('UTC', 'UTC'),
  ]) {
    test('the city of $zone is $city', () => expect(zoneCity(zone), city));
  }
}
