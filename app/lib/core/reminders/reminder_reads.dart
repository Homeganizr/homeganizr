import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/gen/homeganizr_api.dart';
import '../device/device.dart';
import '../query/query.dart';
import 'reminder_plan.dart';

part 'reminder_reads.g.dart';

Future<ReminderTasks> readReminderTasks(HomeganizrApi api, {CancelToken? cancel}) async {
  final now = await api.now.getNow(cancelToken: cancel);
  return (now: now, upcoming: await api.now.getUpcoming(cancelToken: cancel));
}

/// [now] is the time at which the read starts.
Future<ReminderThings> readReminderThings(HomeganizrApi api, {required DateTime now, CancelToken? cancel}) async {
  final expiring = await api.items.listExpiringItems(cancelToken: cancel);
  return (at: now, expiring: expiring, low: await api.items.listLowItems(cancelToken: cancel));
}

/// The tasks to remind of. Their own read, not the one of a screen: a screen drops its answer when it closes.
@riverpod
class TasksToRemind extends _$TasksToRemind with Query<ReminderTasks> {
  @override
  Answer<ReminderTasks> build() => query(
    rereadOn: {LiveEvent.tasks, LiveEvent.places, LiveEvent.members, LiveEvent.household},
    dayOf: (tasks) => tasks.now.today,
  );

  @override
  Future<ReminderTasks> read(HomeganizrApi api, CancelToken cancel) => readReminderTasks(api, cancel: cancel);
}

/// The lists of things to remind of.
@riverpod
class ThingsToRemind extends _$ThingsToRemind with Query<ReminderThings> {
  @override
  Answer<ReminderThings> build() => query(
    rereadOn: {LiveEvent.items, LiveEvent.places, LiveEvent.household},
    dayOf: (things) => things.expiring.today,
  );

  @override
  Future<ReminderThings> read(HomeganizrApi api, CancelToken cancel) =>
      readReminderThings(api, now: ref.read(deviceTimeProvider).now(), cancel: cancel);
}
