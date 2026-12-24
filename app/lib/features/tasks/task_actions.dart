import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderListenableSelect;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/api/server_message.dart';
import '../../core/query/query.dart';
import '../../core/query/query_hub.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import '../../core/session/session_epoch.dart';
import 'now_query.dart';
import 'task_row.dart';
import 'upcoming_query.dart';

part 'task_actions.g.dart';

enum TaskAction { complete, discard }

/// The session that is open, or null. Watch it in `build` for a state that may not reach the next session.
final ProviderListenable<int?> openSession = sessionProvider.select(
  (session) => session is SignedIn ? session.epoch : null,
);

/// What this window asked the server to do with occurrences: done, discard, undo. It belongs to the session, not to a
/// screen: a write goes on after its screen is left, and its task is busy on every screen meanwhile.
///
/// The queries hold only what the server said. The state, [AskedTasks], is laid over that:
///
/// ```dart
/// final lists = ref.watch(taskActionsProvider).overNow(ref.watch(nowTasksProvider));
/// ```
///
/// It has its own overlay and not a `Changes` provider, because an action is more than a change of one list: it shows on
/// two screens at once, a refusal can mean that the task is done or that it is open, and an undo also turns back the
/// occurrence that its action opened.
///
/// A screen does not call [act] and [undo] itself. `UndoWindow` does, which also keeps the row in its place for the
/// undo time.
@Riverpod(keepAlive: true)
class TaskActions extends _$TaskActions {
  /// The last write about each occurrence: whether it was carried out. The next one waits for it, so that the server
  /// never sees them out of order.
  final _last = <String, Future<bool>>{};
  final _tellRefusal = <void Function(String occurrenceId, Refused<Object?> refused)>{};

  @override
  AskedTasks build() {
    ref.watch(openSession);
    _last.clear();
    return const AskedTasks._({});
  }

  /// Calls [tell] for each refusal, whichever screen sent the write, until the function that this returns is called.
  /// The member may have gone from Now to Upcoming, or away and back, before the answer came.
  void Function() onRefused(void Function(String occurrenceId, Refused<Object?> refused) tell) {
    _tellRefusal.add(tell);
    return () => _tellRefusal.remove(tell);
  }

  /// Sends "done" or "discard" for [row] at once. The row leaves the lists at once too.
  ///
  /// [group] and [order] (the keys of the group as shown) say where it stood, to lay it back there. Answers the date of
  /// the next occurrence, when one follows. While a write about it is on its way, this does nothing.
  Future<String?> act(
    TaskAction action,
    TaskRow row, {
    required TaskSurface surface,
    required String group,
    required List<String> order,
  }) {
    final id = row.occurrenceId!;
    if (state.isBusy(id)) return Future.value();
    _forgetSettled();
    _set(id, _Asked(row: row, surface: surface, group: group, order: order, open: false, onTheirWay: 1));
    return _send(
      id,
      send: (client) async => switch (action) {
        TaskAction.complete => (await client.completeOccurrence(occurrenceId: id)).nextDate,
        TaskAction.discard => (await client.discardOccurrence(occurrenceId: id)).nextDate,
      },
      // Somebody else handled it a moment before: it is not open. After any other refusal it still is.
      openWhenRefused: (refused) => !isHandledElsewhere(refused),
    );
  }

  /// Takes back the last action on [row]: it is in the lists again at once, where it stood. The request goes when the
  /// action has been answered, and never when that action was refused.
  ///
  /// [next] is the date that [act] answered. The occurrence on it leaves again, and no other one.
  Future<void> undo(
    TaskRow row, {
    required TaskSurface surface,
    required String group,
    required List<String> order,
    String? next,
  }) {
    final id = row.occurrenceId!;
    // Nothing is left of an action that was answered and forgotten. It was carried out: a refused one has no Undo.
    final before =
        state._asked[id] ??
        _Asked(row: row, surface: surface, group: group, order: order, open: true, onTheirWay: 0, answered: true);
    _set(id, before.copyWith(open: true, onTheirWay: before.onTheirWay + 1, next: next));
    return _send(
      id,
      send: (client) async {
        await client.undoOccurrence(occurrenceId: id);
        return null;
      },
      // It stays done or discarded.
      openWhenRefused: (_) => false,
      onlyAfterSuccess: true,
    );
  }

  Future<String?> _send(
    String id, {
    required Future<String?> Function(NowClient client) send,
    required bool Function(Refused<Object?> refused) openWhenRefused,
    bool onlyAfterSuccess = false,
  }) async {
    final sameSession = ref.read(sessionEpochProvider).mark();
    final before = _last[id];
    final carriedOut = Completer<bool>();
    _last[id] = carriedOut.future;
    // The lists are read again below, when it is known what a refusal means.
    final outcome = before == null || await before || !onlyAfterSuccess ? await _write((api) => send(api.now)) : null;
    // Nothing of a session that ended reaches the next one.
    if (!sameSession() || outcome is Dropped) return null;

    final next = outcome is Done<String?> ? outcome.data : null;
    final asked = state._asked[id]!;
    final queries = ref.read(queryHubProvider);
    _set(
      id,
      asked.copyWith(
        onTheirWay: asked.onTheirWay - 1,
        settledAt: queries.lastRead,
        answered: true,
        open: outcome is Refused<String?> ? openWhenRefused(outcome) : null,
        next: next,
      ),
    );
    carriedOut.complete(outcome is Done);
    // Every list that follows the tasks. Reads on their way are given up: they started before the answer.
    queries.event(LiveEvent.tasks);
    if (outcome is Refused<String?>) {
      for (final tell in _tellRefusal.toList()) {
        tell(id, outcome);
      }
    }
    return next;
  }

  /// [write], which keeps the server's words only for a 4xx. Here a server that is busy for a moment (503) says so too.
  Future<Outcome<String?>> _write(Future<String?> Function(HomeganizrApi api) send) async {
    String? busy;
    final outcome = await write<String?>(ref, (api) async {
      try {
        return await send(api);
      } on ServerMessage catch (error) {
        if (error.code == 'unavailable') busy = error.text;
        rethrow;
      }
    }, after: (_) {});
    return switch (outcome) {
      Refused(words: null, :final status, :final code) when busy != null => Refused(
        words: busy,
        status: status,
        code: code,
      ),
      _ => outcome,
    };
  }

  void _set(String id, _Asked asked) => state = AskedTasks._({...state._asked, id: asked});

  /// Forgets what every list that is still kept already says by itself. It only saves memory: an [_Asked] that is
  /// settled stops counting without this.
  void _forgetSettled() {
    final kept = <Answer<Object>>[
      // Reading a provider that is not there would open it. The `provider.exist` that Riverpod names instead is not in
      // version 3.5.
      // ignore: deprecated_member_use
      if (ref.exists(nowTasksProvider)) ref.read(nowTasksProvider),
      // ignore: deprecated_member_use
      if (ref.exists(upcomingTasksProvider)) ref.read(upcomingTasksProvider),
    ].where((answer) => answer.data != null);
    final settled = [
      for (final MapEntry(key: id, value: asked) in state._asked.entries)
        if (kept.every((answer) => !asked.countsOver(answer.readNumber)) && asked.onTheirWay == 0) id,
    ];
    if (settled.isEmpty) return;
    settled.forEach(_last.remove);
    state = AskedTasks._({...state._asked}..removeWhere((id, _) => settled.contains(id)));
  }
}

/// Whether a refusal says that somebody handled the occurrence elsewhere, or that it is gone. The member needs no note:
/// the list that is read again says it.
bool isHandledElsewhere(Refused<Object?> refused) =>
    const {'occurrence_not_open', 'occurrence_not_found'}.contains(refused.code);

/// What this window asked for about one occurrence. It counts over an answer of the server:
///
/// - while a write about it waits or is on its way, whatever answer lands;
/// - afterwards, over the answer to a read that started before the last write was answered: that read cannot know the
///   end of the story.
///
/// A read that started later is the server's word. A read that failed brings no answer, so it changes nothing.
@immutable
final class _Asked {
  const _Asked({
    required this.row,
    required this.surface,
    required this.group,
    required this.order,
    required this.open,
    required this.onTheirWay,
    this.settledAt,
    this.answered = false,
    this.next,
  });

  /// The row as it was shown, and where. It is laid back on that screen only.
  final TaskRow row;
  final TaskSurface surface;
  final String group;
  final List<String> order;

  /// Whether the occurrence is to be in the lists (undone, or refused) or not (done, discarded).
  final bool open;

  /// How many writes about it wait or are on their way.
  final int onTheirWay;

  /// The last read that had started when the last write was answered.
  final int? settledAt;

  /// Whether the action was answered, so that [next] is known. Null then means that nothing follows.
  final bool answered;

  /// The date of the occurrence that the action opened after this one.
  final String? next;

  bool countsOver(int readNumber) => onTheirWay > 0 || settledAt == null || readNumber <= settledAt!;

  _Asked copyWith({bool? open, int? onTheirWay, int? settledAt, bool? answered, String? next}) => _Asked(
    row: row,
    surface: surface,
    group: group,
    order: order,
    open: open ?? this.open,
    onTheirWay: onTheirWay ?? this.onTheirWay,
    settledAt: settledAt ?? this.settledAt,
    answered: answered ?? this.answered,
    next: next ?? this.next,
  );
}

/// What this window asked for, by occurrence. See [TaskActions].
@immutable
final class AskedTasks {
  const AskedTasks._(this._asked);

  final Map<String, _Asked> _asked;

  /// Whether a write about this occurrence waits or is on its way: its controls are busy, on every screen.
  bool isBusy(String? occurrenceId) => (_asked[occurrenceId]?.onTheirWay ?? 0) > 0;

  /// The lists of Now as the member is to see them, or null before the first answer.
  TaskLists? overNow(Answer<Now> answer) => switch (answer.data) {
    final now? => _over(TaskLists.ofNow(now), TaskSurface.now, answer.readNumber),
    null => null,
  };

  /// The dates of Upcoming as the member is to see them, the earliest first, or null before the first answer.
  ///
  /// The nearest occurrence of a task has an `occurrenceId`, and the later dates of a calendar task have none. After
  /// "done early" the next answer gives the following date its occurrence. While an undo counts, that date is a plain
  /// row again; for a task that repeats after completion it leaves, because it came from that completion.
  TaskLists? overUpcoming(Answer<Upcoming> answer) => switch (answer.data) {
    final upcoming? => _over(TaskLists.ofUpcoming(upcoming), TaskSurface.upcoming, answer.readNumber),
    null => null,
  };

  TaskLists _over(TaskLists lists, TaskSurface surface, int readNumber) {
    final counting = {
      for (final MapEntry(key: id, value: asked) in _asked.entries)
        if (asked.countsOver(readNumber)) id: asked,
    };
    if (counting.isEmpty) return lists;

    // For each task with an undo: the occurrence that the undone action opened, by its date.
    final following = {
      for (final MapEntry(key: id, value: asked) in counting.entries)
        if (asked.open && asked.next != null) asked.row.taskId: (undone: id, date: asked.next),
    };
    bool isFollowing(TaskRow row) => switch (following[row.taskId]) {
      (:final undone, :final date) => row.occurrenceId != null && row.occurrenceId != undone && row.date == date,
      null => false,
    };

    final sent = {
      for (final rows in lists.groups.values)
        for (final row in rows) row.occurrenceId,
    };
    final groups = {
      for (final MapEntry(key: group, value: rows) in lists.groups.entries)
        group: [
          for (final row in rows)
            if (counting[row.occurrenceId]?.open == false)
              ...const <TaskRow>[]
            else if (!isFollowing(row))
              row
            else if (surface == TaskSurface.upcoming && row.schedule is CalendarSchedule)
              row.withoutOccurrence(),
        ],
    };

    // An undone row that the answer lacks is laid back where it stood. Not beside another occurrence of its task that
    // can be acted on, such as the one that an edit elsewhere put in its place. Before the action is answered, the
    // occurrence that it opened cannot be told apart from such a one, and the row is laid back.
    final shown = groups.values.expand((rows) => rows).toList();
    bool hasAnother(_Asked asked, String id) =>
        shown.any((row) => row.taskId == asked.row.taskId && row.occurrenceId != null && row.occurrenceId != id);
    final back = {
      for (final MapEntry(key: id, value: asked) in counting.entries)
        if (asked.open && asked.surface == surface && !sent.contains(id) && !(asked.answered && hasAnother(asked, id)))
          id: asked,
    };
    for (final group in {for (final asked in back.values) asked.group}) {
      groups[group] = laidIn(groups[group] ?? const [], (row) => row.key, [
        for (final MapEntry(key: id, value: asked) in back.entries)
          if (asked.group == group) (key: id, item: asked.row, order: asked.order),
      ]);
    }
    return TaskLists(today: lists.today, groups: surface == TaskSurface.now ? groups : sortedDates(groups));
  }
}
