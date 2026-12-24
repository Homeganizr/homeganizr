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
  String? place,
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
  'place_id': ?place,
  'done_before': doneBefore,
};

Map<String, Object?> preview(String sentence, {String? note, List<String> dates = const ['2026-12-12']}) => {
  'sentence': sentence,
  'note': ?note,
  'nextDates': dates,
};
