/// What naming a row needs to know of it: its task, its occurrence when it is one, and whether it waits out the time of
/// its Undo.
typedef NamedRow = ({String taskId, String? occurrenceId, bool pending});

/// The names given on one date: by occurrence, by task (its row that is not waiting), and all of them.
typedef DateNames = ({Map<String, String> byOccurrence, Map<String, String> byTask, Set<String> all});

/// Names the rows of each date, from the names they had [before], so that a row is the same widget (and keeps the focus)
/// as long as it is the same thing on screen, and no two rows of a date share a name:
///
/// 1. an occurrence keeps the name it had: the row that is completed, waits and is undone is one row, and the next one
///    of its task, beside it on the same date, keeps its own when that time ends;
/// 2. a row that is not waiting takes the name that its task's row had on that date: a plain row that becomes the open
///    occurrence, or turns back, is the same row;
/// 3. any other row takes a new name: its task's if free, never one in use on the date or used there [before].
///
/// The same rows and names always give the same answer.
({Map<String, List<String>> names, Map<String, DateNames> after}) nameRows(
  Map<String, DateNames> before,
  Map<String, List<NamedRow>> lists,
) {
  final names = <String, List<String>>{};
  final after = <String, DateNames>{};
  for (final MapEntry(key: date, value: rows) in lists.entries) {
    final was = before[date];
    final used = <String>{};
    final out = List<String?>.filled(rows.length, null);
    void take(int at, String? name) {
      if (name != null && out[at] == null && used.add(name)) out[at] = name;
    }

    for (final (at, row) in rows.indexed) {
      if (row.occurrenceId case final id?) take(at, was?.byOccurrence[id]);
    }
    for (final (at, row) in rows.indexed) {
      if (!row.pending) take(at, was?.byTask[row.taskId]);
    }
    for (final (at, row) in rows.indexed) {
      for (var n = 0; out[at] == null; n++) {
        final name = n == 0 ? row.taskId : '${row.taskId}~$n';
        if (!(was?.all.contains(name) ?? false)) take(at, name);
      }
    }
    final named = names[date] = out.cast<String>();
    final byOccurrence = <String, String>{};
    final byTask = <String, String>{};
    for (final (at, row) in rows.indexed) {
      if (row.occurrenceId case final id?) byOccurrence[id] = named[at];
      if (!row.pending) byTask.putIfAbsent(row.taskId, () => named[at]);
    }
    after[date] = (byOccurrence: byOccurrence, byTask: byTask, all: used);
  }
  return (names: names, after: after);
}
