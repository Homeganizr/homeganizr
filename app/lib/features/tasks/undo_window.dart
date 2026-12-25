import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/format/format.dart';
import '../../core/l10n/gen/app_localizations.dart';
import '../../core/l10n/language.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'now_query.dart';
import 'task_actions.dart';
import 'task_row.dart';
import 'upcoming_query.dart';

part 'undo_window.g.dart';

/// Done, discard and undo on one screen, for as long as that screen is open.
///
/// The request goes at the press (see `TaskActions`). The row stays in its place for 6 seconds with an Undo key, folds
/// away, and is gone. The state is only what this window did in those seconds; it goes with the screen and with the
/// session.
///
/// ```dart
/// final window = ref.watch(undoWindowProvider(TaskSurface.now));
/// final items = window.over(lists); // what the screen shows, by group
/// ```
///
/// One press, one request: [done] and [discard] do nothing while a write about the occurrence is on its way, on whichever
/// screen it was asked, or while its row waits.
@riverpod
class UndoWindow extends _$UndoWindow {
  /// The end of the undo time, then of the fold, for each row that waits.
  final _timers = <String, Timer>{};

  /// The occurrence that the last announcement was about.
  String? _saidAbout;

  @override
  UndoWindowState build(TaskSurface surface) {
    ref
      ..watch(sessionNumberProvider)
      ..onDispose(ref.watch(taskActionsProvider.notifier).onRefused(_refused))
      ..onDispose(() {
        _saidAbout = null;
        for (final timer in _timers.values) {
          timer.cancel();
        }
        _timers.clear();
      });
    return const UndoWindowState();
  }

  void done(TaskRow row, String group) => _act(TaskAction.complete, row, group);

  void discard(TaskRow row, String group) => _act(TaskAction.discard, row, group);

  void undo(String occurrenceId) {
    final waiting = state.waiting[occurrenceId];
    if (waiting == null || waiting.leaving) return;
    final WaitingRow(:row, :group, :order, :next) = waiting;
    _drop(occurrenceId, note: null);
    _say(occurrenceId, _texts.screensNowBackAnnounce(title: row.title));
    unawaited(
      ref.read(taskActionsProvider.notifier).undo(row, surface: surface, group: group, order: order, next: next),
    );
  }

  /// The row has folded away. Give it to `TaskCard.onGone`.
  void gone(String occurrenceId) {
    if (state.waiting[occurrenceId]?.leaving ?? false) _left(occurrenceId);
  }

  /// Shows [note] above the list until the next action.
  void tell(TaskNote note) => state = state._with(note: () => note, at: null);

  void _act(TaskAction action, TaskRow row, String group) {
    final id = row.occurrenceId;
    if (id == null || state.waiting.containsKey(id) || ref.read(taskActionsProvider).isBusy(id)) return;
    final order = [for (final item in _shown()?[group] ?? const <TaskItem>[]) item.row.key];
    final waiting = WaitingRow(row: row, group: group, order: order, action: action);
    state = state._with(waiting: {...state.waiting, id: waiting}, note: () => null, at: null);
    _timers[id] = Timer(ArcadeMotion.undo, () => _leave(id));
    _say(id, switch (action) {
      TaskAction.complete => _texts.screensNowDoneAnnounce(title: row.title),
      TaskAction.discard => _texts.screensNowDiscardedAnnounce(title: row.title),
    });
    unawaited(
      ref
          .read(taskActionsProvider.notifier)
          .act(action, row, surface: surface, group: group, order: order)
          .then((next) => _answered(id, next)),
    );
  }

  /// The date of the next one joins the row, and what a screen reader says, while the row still waits.
  void _answered(String id, NextOccurrence? next) {
    if (next == null || !ref.mounted) return;
    final waiting = state.waiting[id];
    if (waiting == null || waiting.leaving) return;
    state = state._with(
      waiting: {
        ...state.waiting,
        id: waiting._with(next: next),
      },
    );
    // Something newer, about another row, stays.
    if (_saidAbout != id) return;
    _say(id, nextOneWords(_texts, ref.read(formatProvider), next.date, today: _today));
  }

  void _leave(String id) {
    state = state._with(waiting: {...state.waiting, id: state.waiting[id]!._with(leaving: true)});
    // The card tells when it has folded away, at once with reduced motion. This is for a card that is not drawn.
    _timers[id] = Timer(ArcadeMotion.leave * 2, () => _left(id));
  }

  void _left(String id) {
    _drop(id, note: state.note);
    if (_saidAbout == id) _saidAbout = null;
  }

  void _drop(String id, {required TaskNote? note}) {
    _timers.remove(id)?.cancel();
    state = state._with(waiting: {...state.waiting}..remove(id), note: () => note, at: note == null ? null : state.at);
  }

  /// Any screen may have sent it: the member is told on the one that is open. The note stands where the row was pressed.
  /// Pressed on the other screen, it stands at the row here, or above the list when the row is not here.
  void _refused(String id, Refused<Object?> refused, PressedRow pressed) {
    _left(id);
    final note = TaskNote._of(refused);
    final at = note == null ? null : (pressed.surface == surface ? pressed : _placeOf(id));
    state = state._with(note: () => note, at: at);
    // A note in a row is no live region: it is said from here, once. The one above the list says itself.
    if (note != null && at != null) _say(id, note.words(_texts, ref.read(formatProvider)));
  }

  PressedRow? _placeOf(String id) {
    for (final MapEntry(key: group, value: items) in (_shown() ?? const <String, List<TaskItem>>{}).entries) {
      for (final item in items) {
        if (item.row.occurrenceId != id) continue;
        return (row: item.row, surface: surface, group: group, order: [for (final other in items) other.row.key]);
      }
    }
    return null;
  }

  void _say(String id, String words) {
    _saidAbout = id;
    state = state._with(said: Announcement(words));
  }

  AppLocalizations get _texts => lookupAppLocalizations(ref.read(currentLanguageProvider));

  RowGroups? get _lists {
    final asked = ref.read(taskActionsProvider);
    return switch (surface) {
      TaskSurface.now => asked.overNow(ref.read(nowTasksProvider)),
      TaskSurface.upcoming => asked.overUpcoming(ref.read(upcomingTasksProvider)),
    };
  }

  String? get _today => _lists?.today;

  Map<String, List<TaskItem>>? _shown() => switch (_lists) {
    final lists? => state.over(lists),
    null => null,
  };
}

@immutable
final class UndoWindowState {
  const UndoWindowState({this.waiting = const {}, this.note, this.at, this.said});

  /// The rows in their undo time, by occurrence.
  final Map<String, WaitingRow> waiting;

  /// Shown until the next action. [TaskNote.words] says it.
  final TaskNote? note;

  /// The row that [note] is about: it stands there. Null: it stands above the list, as [topNote].
  final PressedRow? at;

  TaskNote? get topNote => at == null ? note : null;

  /// The last words for a screen reader. The screen listens to it, and gives each new one to `announce`.
  final Announcement? said;

  /// What the screen shows by group: [lists], with the rows that wait where they stood. A filter hides an open row and
  /// never one that waits, so that its Undo stays until the end.
  Map<String, List<TaskItem>> over(RowGroups lists) {
    final groups = {
      for (final MapEntry(key: group, value: rows) in lists.groups.entries)
        group: [
          for (final row in rows)
            if (!waiting.containsKey(row.key)) TaskItem(row),
        ],
    };
    // Only a date of Upcoming can be missing: a section of Now is always there.
    var missing = waiting.values.any((one) => !groups.containsKey(one.group));
    for (final group in {for (final one in waiting.values) one.group}) {
      groups[group] = laidIn(groups[group] ?? const [], (item) => item.row.key, [
        for (final MapEntry(key: id, value: one) in waiting.entries)
          if (one.group == group) (key: id, item: TaskItem(one.row, waiting: one), order: one.order),
      ]);
    }
    if ((note, at) case (final note?, final at?)) missing = _layNote(groups, note, at) || missing;
    return missing ? sortedDates(groups) : groups;
  }

  /// Puts [note] on the row that was pressed, or in its place when the row is gone. True when that added a group.
  bool _layNote(Map<String, List<TaskItem>> groups, TaskNote note, PressedRow at) {
    final id = at.row.occurrenceId;
    for (final MapEntry(key: group, value: items) in groups.entries) {
      final index = items.indexWhere((item) => item.row.occurrenceId == id);
      if (index < 0) continue;
      final TaskItem(:row, :waiting) = items[index];
      groups[group] = [...items]..[index] = TaskItem(row, waiting: waiting, note: note);
      return false;
    }
    final added = !groups.containsKey(at.group);
    groups[at.group] = laidIn(groups[at.group] ?? const [], (item) => item.row.key, [
      (key: at.row.key, item: TaskItem(at.row, note: note, gone: true), order: at.order),
    ]);
    return added;
  }

  /// [at] goes with [note]: it counts only when a note is given.
  UndoWindowState _with({
    Map<String, WaitingRow>? waiting,
    TaskNote? Function()? note,
    PressedRow? at,
    Announcement? said,
  }) => UndoWindowState(
    waiting: waiting ?? this.waiting,
    note: note == null ? this.note : note(),
    at: note == null ? this.at : at,
    said: said ?? this.said,
  );
}

/// Each one is new, so that the same sentence is said twice when it happens twice.
final class Announcement {
  Announcement(this.words);
  final String words;
}

/// One row of the screen: open, in its undo time, or only the note about a row that is gone.
@immutable
final class TaskItem {
  const TaskItem(this.row, {this.waiting, this.note, this.gone = false});

  final TaskRow row;
  final WaitingRow? waiting;

  /// About what was pressed on this row. It shows under it.
  final TaskNote? note;

  /// The row is not in the list any more: [note] stands in its place.
  final bool gone;
}

/// A row in its undo time. It is this window's own, as the member last saw it.
@immutable
final class WaitingRow {
  const WaitingRow({
    required this.row,
    required this.group,
    required this.order,
    required this.action,
    this.leaving = false,
    this.next,
  });

  final TaskRow row;
  final String group;
  final List<String> order;
  final TaskAction action;

  /// The time is over and the row folds away. No answer joins it, and Undo does nothing.
  final bool leaving;

  /// The next occurrence, when the server has answered and one follows.
  final NextOccurrence? next;

  WaitingRow _with({bool? leaving, NextOccurrence? next}) => WaitingRow(
    row: row,
    group: group,
    order: order,
    action: action,
    leaving: leaving ?? this.leaving,
    next: next ?? this.next,
  );
}

/// "Next one on Mon 4 Jan."
String nextOneWords(AppLocalizations texts, Format format, String next, {String? today}) =>
    texts.screensNowNextOne(date: format.shortDay(next, today: today));

/// A plain line at a row or above the list, until the next action.
@immutable
sealed class TaskNote {
  const TaskNote();

  /// What a refusal says to the member. Null when the list that is read again says it.
  static TaskNote? _of(Refused<Object?> refused) {
    if (isHandledElsewhere(refused)) return null;
    return switch (refused) {
      Refused(code: 'cannot_undo') => const TooLateToUndo(),
      Refused(status: 429, :final words?) => ServerWords(words),
      Refused(code: 'too_many_tasks' || 'unavailable', :final words?) => ServerWords(words),
      _ => const DidNotWork(),
    };
  }

  String words(AppLocalizations texts, Format format) => switch (this) {
    ServerWords(:final text) => text,
    TooLateToUndo() => texts.screensNowTooLate,
    DidNotWork() => texts.screensNowNoteFailed,
    SavedForLater(:final date) => texts.screensNowSavedLater(date: format.longDay(date)),
  };
}

/// A limit, or a server that is busy for a moment.
final class ServerWords extends TaskNote {
  const ServerWords(this.text);
  final String text;
}

final class TooLateToUndo extends TaskNote {
  const TooLateToUndo();
}

final class DidNotWork extends TaskNote {
  const DidNotWork();
}

/// The editor saved a task that first shows on Now on a later [date].
final class SavedForLater extends TaskNote {
  const SavedForLater(this.date);
  final String date;
}
