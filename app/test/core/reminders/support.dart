import 'dart:async';

import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/reminders/reminder.dart';
import 'package:homeganizr/core/reminders/reminder_plan.dart';

import '../../features/tasks/entries.dart' as entries;

/// The notifications of a phone, in memory.
class FakeDevice implements ReminderDevice {
  final scheduled = <int, Reminder>{};
  final visible = <int, Reminder>{};

  /// "schedule", "cancel" or "clear", and "refresh on" or "refresh off", in their order.
  final log = <String>[];
  String? kept;
  bool allowed = true;

  /// What the member answers when the system asks.
  bool answer = true;
  int asked = 0;
  void Function(String address)? tap;

  /// Called before each notification is planned.
  void Function()? onSchedule;

  /// While set, [waiting] waits for it.
  Completer<void>? slow;

  List<String> get titles => [for (final one in scheduled.values) one.title];

  /// The time comes for everything that is due until [now].
  void arrive(DateTime now) {
    for (final one in scheduled.values.where((one) => !one.at.isAfter(now)).toList()) {
      visible[one.id] = scheduled.remove(one.id)!;
    }
  }

  @override
  Future<void> open(void Function(String address) onTap) async => tap = onTap;
  @override
  Future<bool> isAllowed() async => allowed;
  @override
  Future<bool> ask() async {
    asked += 1;
    return allowed = answer;
  }

  @override
  Future<Map<int, String>> waiting() async {
    await slow?.future;
    return {for (final one in scheduled.values) one.id: markOf(one)};
  }

  @override
  Future<Set<int>> shown() async => visible.keys.toSet();
  @override
  Future<void> schedule(Reminder reminder) async {
    onSchedule?.call();
    log.add('schedule');
    scheduled[reminder.id] = reminder;
  }

  @override
  Future<void> cancel(int id) async {
    log.add('cancel');
    scheduled.remove(id);
    visible.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    log.add('clear');
    scheduled.clear();
    visible.clear();
  }

  @override
  Future<String?> note() async => kept;
  @override
  Future<void> keepNote(String? text) async => kept = text;
  @override
  Future<void> refreshInBackground() async => log.add('refresh on');
  @override
  Future<void> endRefreshInBackground() async => log.add('refresh off');
}

/// The tasks as the phone reads them.
ReminderTasks tasksOf({
  String today = '2026-12-02',
  List<Object?> dueToday = const [],
  List<Object?> stillOpen = const [],
  List<Object?> anyTime = const [],
  Map<String, List<Map<String, Object?>>> days = const {},
}) => (
  now: Now.fromJson(entries.now(today: today, dueToday: dueToday, stillOpen: stillOpen, anyTime: anyTime)),
  upcoming: Upcoming.fromJson(entries.upcoming(days, today: today)),
);
