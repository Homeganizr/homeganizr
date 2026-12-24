import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/format/format.dart';
import '../../core/l10n/gen/app_localizations.dart';
import '../../core/l10n/language.dart';
import '../../core/query/write.dart';
import '../../design/tokens.dart';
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

  /// What waits for a moment before it is announced.
  String? _toSay;
  Timer? _speak;

  @override
  UndoWindowState build(TaskSurface surface) {
    ref
      ..watch(openSession)
      ..onDispose(ref.watch(taskActionsProvider.notifier).onRefused(_refused))
      ..onDispose(() {
        _speak?.cancel();
        _toSay = _saidAbout = null;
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

  /// Shows [note] until the next action.
  void tell(TaskNote note) => state = state._with(note: () => note);

  void _act(TaskAction action, TaskRow row, String group) {
    final id = row.occurrenceId;
    if (id == null || state.waiting.containsKey(id) || ref.read(taskActionsProvider).isBusy(id)) return;
    final order = [for (final item in _shown()?[group] ?? const <TaskItem>[]) item.row.key];
    final waiting = WaitingRow(row: row, group: group, order: order, action: action);
    state = state._with(waiting: {...state.waiting, id: waiting}, note: () => null);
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
  void _answered(String id, String? next) {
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
    final words = nextOneWords(_texts, ref.read(formatProvider), next, today: _today);
    _say(id, _toSay == null ? words : '$_toSay $words');
  }

  void _leave(String id) {
    state = state._with(waiting: {...state.waiting, id: state.waiting[id]!._with(leaving: true)});
    // The card tells when it has folded away, at once with reduced motion. This is for a card that is not drawn.
    _timers[id] = Timer(ArcadeMotion.leave * 2, () => _left(id));
  }

  /// The row went, and what was announced about it goes too: a discarded task leaves no trace.
  void _left(String id) {
    _drop(id, note: state.note);
    if (_saidAbout != id) return;
    _speak?.cancel();
    _toSay = _saidAbout = null;
    state = state._with(said: '');
  }

  void _drop(String id, {required TaskNote? note}) {
    _timers.remove(id)?.cancel();
    state = state._with(waiting: {...state.waiting}..remove(id), note: () => note);
  }

  /// Any screen may have sent it: the member is told on the one that is open.
  void _refused(String id, Refused<Object?> refused) {
    _left(id);
    state = state._with(note: () => TaskNote._of(refused));
  }

  /// Empties the region first, so that the same sentence is read twice when it is said twice. A second sentence about
  /// the same row within that moment joins the first.
  void _say(String id, String words) {
    _saidAbout = id;
    _toSay = words;
    _speak?.cancel();
    _speak = Timer(const Duration(milliseconds: 40), () {
      _toSay = null;
      state = state._with(said: words);
    });
    state = state._with(said: '');
  }

  AppLocalizations get _texts => lookupAppLocalizations(ref.read(currentLanguageProvider));

  TaskLists? get _lists {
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
  const UndoWindowState({this.waiting = const {}, this.note, this.said = ''});

  /// The rows in their undo time, by occurrence.
  final Map<String, WaitingRow> waiting;

  /// Shown above the list until the next action. [TaskNote.words] says it.
  final TaskNote? note;

  /// For a screen reader. Give it to a `SpokenRegion`.
  final String said;

  /// What the screen shows by group: [lists], with the rows that wait where they stood. A filter hides an open row and
  /// never one that waits, so that its Undo stays until the end.
  Map<String, List<TaskItem>> over(TaskLists lists) {
    final groups = {
      for (final MapEntry(key: group, value: rows) in lists.groups.entries)
        group: [
          for (final row in rows)
            if (!waiting.containsKey(row.key)) TaskItem(row),
        ],
    };
    // Only a date of Upcoming can be missing: a section of Now is always there.
    final missing = waiting.values.any((one) => !groups.containsKey(one.group));
    for (final group in {for (final one in waiting.values) one.group}) {
      groups[group] = laidIn(groups[group] ?? const [], (item) => item.row.key, [
        for (final MapEntry(key: id, value: one) in waiting.entries)
          if (one.group == group) (key: id, item: TaskItem(one.row, waiting: one), order: one.order),
      ]);
    }
    return missing ? sortedDates(groups) : groups;
  }

  UndoWindowState _with({Map<String, WaitingRow>? waiting, TaskNote? Function()? note, String? said}) =>
      UndoWindowState(
        waiting: waiting ?? this.waiting,
        note: note == null ? this.note : note(),
        said: said ?? this.said,
      );
}

/// One row of the screen: open, or in its undo time.
@immutable
final class TaskItem {
  const TaskItem(this.row, {this.waiting});

  final TaskRow row;
  final WaitingRow? waiting;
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

  /// The date of the next occurrence, when the server has answered and one follows.
  final String? next;

  WaitingRow _with({bool? leaving, String? next}) => WaitingRow(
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

/// A plain line above the list, until the next action.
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
