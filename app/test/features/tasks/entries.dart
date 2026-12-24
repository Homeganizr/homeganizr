/// Entries of Now as the server writes them.
library;

Map<String, Object?> member(String name, {String colour = 'yellow'}) => {'id': name, 'name': name, 'colour': colour};
Map<String, Object?> place(String name) => {'id': name, 'name': name};

const oneOff = {
  'kind': 'oneOff',
  'when': {'mode': 'noDate'},
};

Map<String, Object?> afterCompletion(int every, String unit) => {
  'kind': 'afterCompletion',
  'every': every,
  'unit': unit,
  'firstDue': '2026-12-02',
};

Map<String, Object?> calendar(Map<String, Object?> rule) => {'kind': 'calendar', 'from': '2026-12-02', 'rule': rule};

/// Its occurrence is `o-<title>`, its task `t-<title>`.
Map<String, Object?> entry(
  String title, {
  Map<String, Object?> schedule = oneOff,
  String? date,
  String? time,
  Map<String, Object?>? assignee,
  Map<String, Object?>? place,
}) => {
  'occurrence_id': 'o-$title',
  'task_id': 't-$title',
  'title': title,
  'schedule': schedule,
  'date': ?date,
  'time_of_day': ?time,
  'assignee': ?assignee,
  'place': ?place,
};

Map<String, Object?> now({
  String today = '2026-12-02',
  List<Object?> dueToday = const [],
  List<Object?> stillOpen = const [],
  List<Object?> anyTime = const [],
}) => {'today': today, 'due_today': dueToday, 'still_open': stillOpen, 'any_time': anyTime};

/// A task of Upcoming. Its id is `t-<title>`.
Map<String, Object?> upcomingTask(
  String title, {
  Map<String, Object?> schedule = oneOff,
  String? time,
  Map<String, Object?>? assignee,
  Map<String, Object?>? place,
}) => {
  'id': 't-$title',
  'title': title,
  'schedule': schedule,
  'time_of_day': ?time,
  'assignee': ?assignee,
  'place': ?place,
};

/// The open occurrence of a task on Upcoming. Its id is `o-<title>`.
Map<String, Object?> openEntry(String title, {bool deadline = false}) => {
  'task_id': 't-$title',
  'occurrence_id': 'o-$title',
  'actionable': true,
  'deadline': deadline,
};

/// A later date of a calendar task: it can only be read.
Map<String, Object?> laterEntry(String title) => {'task_id': 't-$title', 'actionable': false, 'deadline': false};

/// Upcoming on Wednesday 2 December 2026. [tasks] may leave out one that is a plain one-off.
Map<String, Object?> upcoming(
  Map<String, List<Map<String, Object?>>> days, {
  List<Map<String, Object?>> tasks = const [],
}) {
  final known = {for (final task in tasks) task['id']};
  final others = {for (final entry in days.values.expand((entries) => entries)) entry['task_id']! as String}
    ..removeWhere(known.contains);
  return {
    'today': '2026-12-02',
    'from': '2026-12-03',
    'to': '2027-01-06',
    'tasks': [...tasks, for (final id in others) upcomingTask(id.substring(2))],
    'days': [
      for (final MapEntry(:key, :value) in days.entries) {'date': key, 'entries': value},
    ],
  };
}
