import 'package:flutter/foundation.dart';

import '../../core/api/gen/homeganizr_api.dart';

/// The two screens whose rows can be done, discarded and undone.
enum TaskSurface { now, upcoming }

/// The groups of Now, in the order of the screen. Their `name` is the key in [RowGroups.groups]. The groups of Upcoming
/// are its dates.
enum NowSection { today, stillOpen, anyTime }

/// One row of Now or of Upcoming. Both screens turn the server's entries into this, so that what a member does with a
/// row is written once.
@immutable
final class TaskRow {
  const TaskRow({
    required this.taskId,
    required this.title,
    required this.schedule,
    this.occurrenceId,
    this.date,
    this.timeOfDay,
    this.assignee,
    this.places = const [],
    this.steps = const [],
    this.deadline = false,
  });

  /// The task's open occurrence: what is done, discarded or undone. Null for a later date of a calendar task, a row that
  /// can only be read.
  final String? occurrenceId;
  final String taskId;
  final String title;
  final TaskSchedule schedule;

  /// The day of the occurrence. On Upcoming it is always the date under which the row stands.
  final String? date;
  final TimeOfDay? timeOfDay;
  final HouseholdMember? assignee;

  /// In the order that the member chose.
  final List<TaskPlace> places;

  /// With the ticks of the occurrence. Empty on a row that can only be read.
  final List<TaskStep> steps;

  /// Upcoming only: the date is a deadline.
  final bool deadline;

  /// Names the row among the rows of its group. A task is on a date once, except for a row in its undo time beside the
  /// one that followed it.
  String get key => occurrenceId ?? taskId;

  /// The address of its editor.
  String get address => '/tasks/$taskId';

  /// The same row, to be read only.
  TaskRow withoutOccurrence() => TaskRow(
    taskId: taskId,
    title: title,
    schedule: schedule,
    date: date,
    timeOfDay: timeOfDay,
    assignee: assignee,
    places: places,
    deadline: deadline,
  );
}

/// The rows of a screen by group, in the server's order.
@immutable
final class RowGroups {
  const RowGroups({required this.today, required this.groups});

  factory RowGroups.ofNow(Now now) => RowGroups(
    today: now.today,
    groups: {
      NowSection.today.name: now.dueToday.map(_nowRow).toList(),
      NowSection.stillOpen.name: now.stillOpen.map(_nowRow).toList(),
      NowSection.anyTime.name: now.anyTime.map(_nowRow).toList(),
    },
  );

  /// Joins each entry to its task. The dates come in their order.
  factory RowGroups.ofUpcoming(Upcoming upcoming) {
    final tasks = {for (final task in upcoming.tasks) task.id: task};
    return RowGroups(
      today: upcoming.today,
      groups: sortedDates({
        for (final day in upcoming.days)
          day.date: [
            for (final entry in day.entries)
              // The contract says that the task is always there. A row without a title cannot be shown.
              if (tasks[entry.taskId] case final task?)
                TaskRow(
                  occurrenceId: entry.actionable ? entry.occurrenceId : null,
                  taskId: task.id,
                  title: task.title,
                  schedule: task.schedule,
                  date: day.date,
                  timeOfDay: task.timeOfDay,
                  assignee: task.assignee,
                  places: task.places,
                  steps: entry.actionable ? task.steps : const [],
                  deadline: entry.deadline,
                ),
          ],
      }),
    );
  }

  /// The household's day.
  final String today;
  final Map<String, List<TaskRow>> groups;

  static TaskRow _nowRow(NowEntry entry) => TaskRow(
    occurrenceId: entry.occurrenceId,
    taskId: entry.taskId,
    title: entry.title,
    schedule: entry.schedule,
    date: entry.date,
    timeOfDay: entry.timeOfDay,
    assignee: entry.assignee,
    places: entry.places,
    steps: entry.steps,
  );
}

/// The dates that have a row, the earliest first.
Map<String, List<T>> sortedDates<T>(Map<String, List<T>> groups) => {
  for (final date in groups.keys.toList()..sort())
    if (groups[date]!.isNotEmpty) date: groups[date]!,
};

/// Puts [extra] items into [list], each near where it stood in its `order`: after the nearest item that came before it
/// and is still there, else before the nearest one that came after it. The order of the others never changes.
List<T> laidIn<T>(
  List<T> list,
  String Function(T item) keyOf,
  Iterable<({String key, T item, List<String> order})> extra,
) {
  final keys = {for (final one in extra) one.key};
  final out = [
    for (final item in list)
      if (!keys.contains(keyOf(item))) item,
  ];
  for (final (:key, :item, :order) in extra) {
    final at = order.indexOf(key);
    int find(Iterable<String> near) =>
        near.map((other) => out.indexWhere((item) => keyOf(item) == other)).firstWhere((i) => i >= 0, orElse: () => -1);
    final before = find(order.take(at < 0 ? 0 : at).toList().reversed);
    final after = find(order.skip(at + 1));
    out.insert(
      before >= 0
          ? before + 1
          : after >= 0
          ? after
          : at <= 0
          ? 0
          : out.length,
      item,
    );
  }
  return out;
}
