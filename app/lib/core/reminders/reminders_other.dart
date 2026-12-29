/// The notifications of a phone or a tablet: the system's own, planned on the device, and the refresh in the background.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import '../device/device_other.dart';
import '../device/start_other.dart';
import 'background_refresh.dart';
import 'reminder.dart';
import 'reminder_choices.dart';

const _note = 'homeganizr.reminders.sent';

/// The name of the refresh. `AppDelegate.swift` and `Info.plist` have it too.
const _refresh = 'com.usehomeganizr.app.reminders';

class PhoneReminders implements ReminderDevice {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin.resolvePlatformSpecificImplementation();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin.resolvePlatformSpecificImplementation();

  late final Future<void> _ready = _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_notification'),
      // The member is asked when they turn a switch on, and never at the start.
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
    onDidReceiveNotificationResponse: (tapped) => _tapped(tapped.payload),
  );
  void Function(String address)? _onTap;

  void _tapped(String? mark) {
    if (mark == null) return;
    if (mark.split('\n') case [_, final address, ...]) _onTap?.call(address);
  }

  @override
  Future<void> open(void Function(String address) onTap) async {
    _onTap = onTap;
    await _ready;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    // The router goes nowhere before the first frame.
    await WidgetsBinding.instance.endOfFrame;
    if (launch?.didNotificationLaunchApp ?? false) _tapped(launch!.notificationResponse?.payload);
  }

  @override
  Future<bool> isAllowed() async {
    await _ready;
    return Platform.isAndroid
        ? await _android?.areNotificationsEnabled() ?? false
        : (await _ios?.checkPermissions())?.isEnabled ?? false;
  }

  @override
  Future<bool> ask() async {
    await _ready;
    return Platform.isAndroid
        ? await _android?.requestNotificationsPermission() ?? false
        : await _ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  @override
  Future<Map<int, String>> waiting() async {
    await _ready;
    return {for (final one in await _plugin.pendingNotificationRequests()) one.id: one.payload ?? ''};
  }

  @override
  Future<Set<int>> shown() async {
    await _ready;
    return {for (final one in await _plugin.getActiveNotifications()) ?one.id};
  }

  @override
  Future<void> schedule(Reminder reminder) async {
    await _ready;
    await _plugin.zonedSchedule(
      id: reminder.id,
      // The moment itself, so the zone that the phone is in does not count.
      scheduledDate: tz.TZDateTime.from(reminder.at, tz.UTC),
      title: reminder.title,
      body: reminder.body,
      payload: markOf(reminder),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          reminder.kind.name,
          reminder.channel,
          // A phone that hides what is private on its lock screen shows the name of the app alone.
          visibility: NotificationVisibility.private,
          category: AndroidNotificationCategory.reminder,
          styleInformation: BigTextStyleInformation(reminder.body),
        ),
        iOS: const DarwinNotificationDetails(presentBadge: false),
      ),
      // An exact time needs a permission that Android keeps for alarm clocks and calendars.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancel(int id) async {
    await _ready;
    await _plugin.cancel(id: id);
  }

  @override
  Future<void> cancelAll() async {
    await storedUntilNow();
    await _ready;
    await _plugin.cancelAll();
  }

  @override
  Future<String?> note() => readNow(_note);

  @override
  Future<void> keepNote(String? text) =>
      text == null ? SharedPreferencesAsync().remove(_note) : SharedPreferencesAsync().setString(_note, text);

  @override
  Future<void> refreshInBackground() async {
    final work = Workmanager();
    await work.initialize(refreshRemindersInBackground);
    // Android keeps the pace by itself. iOS takes it as the earliest moment, and decides alone.
    const pace = Duration(hours: 4);
    await work.registerPeriodicTask(
      _refresh,
      _refresh,
      frequency: pace,
      initialDelay: pace,
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }

  @override
  Future<void> endRefreshInBackground() => Workmanager().cancelByUniqueName(_refresh);
}

/// Where the system starts the app without a window: another isolate, which shares nothing with the app but the disk.
@pragma('vm:entry-point')
void refreshRemindersInBackground() {
  BackgroundRefresh? refresh;
  Workmanager().executeTask(
    (_, _) async {
      final container = ProviderContainer(retry: (_, _) => null, overrides: await readDeviceToRefresh());
      final running = refresh = BackgroundRefresh(
        container,
        PhoneReminders(),
        keptNow: () => readNow(KeptReminders.key),
        seenNow: () => readNow(KeptReminders.seenKey),
      );
      try {
        // iOS gives 30 seconds.
        await running.run().timeout(const Duration(seconds: 25), onTimeout: running.stop);
      } finally {
        container.dispose();
      }
      return true;
    },
    // Android, for instance when the network goes away.
    onTaskStopped: (_, _) async => refresh?.stop(),
  );
}
