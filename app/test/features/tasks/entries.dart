/// Entries of Now as the server writes them.
library;

Map<String, Object?> member(String name, {String colour = 'yellow'}) => {'id': name, 'name': name, 'colour': colour};

/// A place on a task. It is a room, unless [room] says the one that it is in.
Map<String, Object?> place(String name, {String? id, String? room}) => {
  'id': id ?? name,
  'name': name,
  'room_id': room ?? id ?? name,
};

/// A step of a task: its id is `s-<text>`.
Map<String, Object?> step(String text, {bool ticked = false}) => {'id': 's-$text', 'text': text, 'ticked': ticked};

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
  List<Object?> places = const [],
  List<Object?> steps = const [],
}) => {
  'occurrence_id': 'o-$title',
  'task_id': 't-$title',
  'title': title,
  'schedule': schedule,
  'date': ?date,
  'time_of_day': ?time,
  'assignee': ?assignee,
  'places': places,
  'steps': steps,
};

Map<String, Object?> now({
  String today = '2026-12-02',
  List<Object?> dueToday = const [],
  List<Object?> stillOpen = const [],
  List<Object?> anyTime = const [],
}) => {'today': today, 'due_today': dueToday, 'still_open': stillOpen, 'any_time': anyTime};

/// A task as the editor reads it. Its id is `t-<title>`, unless the test needs a real one.
Map<String, Object?> task(
  String title, {
  String? id,
  String? notes,
  Map<String, Object?> schedule = oneOff,
  String? time,
  String policy = 'staysUntilHandled',
  bool paused = false,
  String? assignee,
  List<String> places = const [],
  List<Object?> steps = const [],
  String? open,
  List<Object?> items = const [],
  List<Object?> doneBefore = const [],
}) => {
  'id': id ?? 't-$title',
  'title': title,
  'notes': ?notes,
  'schedule': schedule,
  'time_of_day': ?time,
  'miss_policy': policy,
  'paused': paused,
  'assignee_id': ?assignee,
  'places': [for (final id in places) place(id)],
  'steps': steps,
  'open_occurrence_id': ?open,
  'items': items,
  'done_before': doneBefore,
};

Map<String, Object?> preview(String sentence, {String? note, List<String> dates = const ['2026-12-12']}) => {
  'sentence': sentence,
  'note': ?note,
  'nextDates': dates,
};

/// A day of Upcoming: each entry is [upcomingEntry].
Map<String, Object?> upcoming(
  Map<String, List<Map<String, Object?>>> days, {
  String today = '2026-12-02',
  String from = '2026-12-03',
  String to = '2027-01-06',
}) {
  final tasks = <Object?, Object?>{};
  final sent = [
    for (final MapEntry(key: date, value: entries) in days.entries)
      {
        'date': date,
        'entries': [
          for (final entry in entries)
            () {
              final task = entry['task']! as Map<String, Object?>;
              tasks[task['id']] = task;
              return entry['entry'];
            }(),
        ],
      },
  ];
  return {'today': today, 'from': from, 'to': to, 'tasks': tasks.values.toList(), 'days': sent};
}

/// Its task is `t-<title>`, and its occurrence `o-<title>` unless [occurrence] names another. A date that can only be
/// read has [plain].
Map<String, Object?> upcomingEntry(
  String title, {
  Map<String, Object?> schedule = oneOff,
  String? occurrence,
  bool plain = false,
  bool deadline = false,
  String? time,
  Map<String, Object?>? assignee,
  List<Object?> places = const [],
  List<Object?> steps = const [],
}) => {
  'task': {
    'id': 't-$title',
    'title': title,
    'schedule': schedule,
    'time_of_day': ?time,
    'assignee': ?assignee,
    'places': places,
    'steps': steps,
  },
  'entry': {
    'task_id': 't-$title',
    if (!plain) 'occurrence_id': occurrence ?? 'o-$title',
    'actionable': !plain,
    'deadline': deadline,
  },
};
