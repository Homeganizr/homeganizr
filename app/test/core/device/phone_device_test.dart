import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/device.dart' hide zoneOffset;
import 'package:homeganizr/core/device/device_other.dart' as phone;
import 'package:homeganizr/core/device/time_zones.dart';
import 'package:homeganizr/core/device/time_zones_other.dart';
import 'package:homeganizr/core/device/window_other.dart';
import 'package:homeganizr/core/household/household_clock.dart';
import 'package:homeganizr/core/server/app_name.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Time extends DeviceTime {
  DateTime clock = DateTime.utc(2026);
  @override
  DateTime now() => clock;
}

void main() {
  test('what the phone has stored is there after the start, and a change is stored', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.withData({
      'homeganizr.language': 'fr',
      'number': 3,
    });
    const storage = DeviceStorage();
    expect(storage.read('homeganizr.language'), isNull);
    await phone.loadStored();
    expect(storage.read('homeganizr.language'), 'fr');
    storage
      ..write('homeganizr.language', 'es')
      ..write('a', '1')
      ..write('a', '2')
      ..remove('homeganizr.language');
    expect(storage.read('homeganizr.language'), isNull);
    expect(storage.read('a'), '2');
    await phone.storeNow('last', 'yes');
    expect(await SharedPreferencesAsync().getAll(), {'number': 3, 'a': '2', 'last': 'yes'});
  });

  group('time zones', () {
    test('the offset follows the clock changes, also under an old name', () {
      final (winter, summer) = (DateTime.utc(2026, 1, 15), DateTime.utc(2026, 7, 15));
      expect(zoneOffset('Europe/Paris', winter), const Duration(hours: 1));
      expect(zoneOffset('Europe/Paris', summer), const Duration(hours: 2));
      expect(zoneOffset('Asia/Calcutta', winter), const Duration(hours: 5, minutes: 30));
      expect(zoneOffset('UTC', winter), Duration.zero);
      expect(zoneOffset('Mars/Olympus_Mons', winter), isNull);
    });

    test('the household has its own day', () {
      final now = DateTime.utc(2026, 12, 24, 11);
      expect(HouseholdClock('Pacific/Auckland', zoneOffset).dayAt(now), '2026-12-25');
      expect(HouseholdClock('America/Los_Angeles', zoneOffset).dayAt(now), '2026-12-24');
    });

    test('the list has names that are in use, and no old one', () {
      final listed = listedTimeZones()!;
      expect(listed, containsAll(['Europe/Kyiv', 'Asia/Kolkata', 'America/Argentina/Buenos_Aires']));
      expect(listed.where((zone) => currentZoneName(zone) != zone || !zone.contains('/')), isEmpty);
      // Reading the list does not take a zone away from the offsets.
      expect(zoneOffset('Asia/Calcutta', DateTime.utc(2026)), isNotNull);
    });
  });

  test('the time that the phone slept counts, and a clock that was put back does not', () {
    final time = _Time()..away();
    time.clock = time.clock.add(const Duration(hours: 8));
    expect(time.elapsed(), lessThan(const Duration(minutes: 1)));
    time.back();
    expect(time.elapsed(), greaterThan(const Duration(hours: 7, minutes: 59)));
    final before = time.elapsed();
    time.away();
    time.clock = time.clock.subtract(const Duration(hours: 3));
    time.back();
    expect((time.elapsed() - before).inMinutes, 0);
  });

  testWidgets('the window is gone when the app is hidden, not at a glance at the control center', (tester) async {
    var gone = 0;
    final stop = watchWindow(() => gone += 1);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(gone, 0);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(gone, 1);
    stop();
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  for (final (platform, width, name) in [
    (TargetPlatform.iOS, 440.0, 'iPhone'),
    (TargetPlatform.iOS, 744.0, 'iPad'),
    (TargetPlatform.android, 1200.0, 'Android'),
  ]) {
    testWidgets('a ${width.round()} wide $name names itself', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      tester.view.display
        ..devicePixelRatio = 3
        ..size = Size(width, 1366) * 3;
      addTearDown(tester.view.display.reset);
      final said = appName(tester.platformDispatcher);
      debugDefaultTargetPlatformOverride = null;
      expect(said, 'Homeganizr/dev ($name)');
    });
  }
}
