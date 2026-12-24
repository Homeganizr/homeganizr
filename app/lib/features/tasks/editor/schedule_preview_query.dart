import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/query/query.dart';

part 'schedule_preview_query.g.dart';

/// What the editor asks to see in plain words: the schedule as it would be saved.
@immutable
class PreviewQuestion {
  const PreviewQuestion({required this.schedule, required this.policy, this.time, required this.today});

  final Schedule schedule;
  final MissPolicy policy;
  final String? time;

  /// The household's day. The dates start from it, so a new day is a new question.
  final String today;

  /// A refusal of one kind of schedule says nothing about another kind.
  Object get _shape => switch (schedule) {
    AfterCompletionInput(:final lastDone) => (AfterCompletionInput, lastDone == null),
    final other => other.runtimeType,
  };

  @override
  bool operator ==(Object other) =>
      other is PreviewQuestion &&
      other.schedule == schedule &&
      other.policy == policy &&
      other.time == time &&
      other.today == today;

  @override
  int get hashCode => Object.hash(schedule, policy, time, today);
}

/// The server's sentence and dates, with the schedule that they are about: an earlier answer stays on screen while the
/// form already holds another one.
typedef PlainWords = ({Schedule schedule, SchedulePreview preview});

/// The schedule of the form in plain words, for the task [taskId], or for a new one.
///
/// The form tells it the question with [ask]. The first one is asked at once; a change of it waits until the member has
/// stopped typing. The last answer or refusal stays meanwhile.
@riverpod
class PlainSchedule extends _$PlainSchedule with Query<PlainWords> {
  static const typingPause = Duration(milliseconds: 300);

  PreviewQuestion? _question;
  Timer? _typing;

  @override
  Answer<PlainWords> build(String? taskId) {
    ref.onDispose(() => _typing?.cancel());
    // The dates of a task that exists start from its open occurrence. Those of a new one depend on no task.
    return query(rereadOn: {if (taskId != null) LiveEvent.tasks}, followsLanguage: true);
  }

  @override
  Future<PlainWords> read(HomeganizrApi api, CancelToken cancel) async {
    final PreviewQuestion(:schedule, :policy, :time) = _question!;
    final preview = await api.schedule.previewSchedule(
      body: schedule,
      taskId: taskId,
      missPolicy: policy,
      timeOfDay: time == null ? null : TimeOfDay(time),
      cancelToken: cancel,
    );
    return (schedule: schedule, preview: preview);
  }

  /// Null while the schedule is not complete: nothing is asked then.
  void ask(PreviewQuestion? question) {
    final before = _question;
    if (question == before) return;
    _question = question;
    _typing?.cancel();
    _typing = null;
    // An answer on its way is about what the form held before.
    final last = state;
    drop();
    final refusalStays = question != null && question._shape == before?._shape;
    state = Answer(
      data: last.data,
      readNumber: last.readNumber,
      failure: refusalStays ? last.failure : null,
      failedIn: refusalStays ? last.failedIn : null,
      reading: question != null,
    );
    if (question == null) return;
    if (before == null) return super.outdated();
    _typing = Timer(typingPause, () {
      _typing = null;
      super.outdated();
    });
  }

  bool get _asks => _question != null && _typing == null;

  @override
  void outdated() => _asks ? super.outdated() : null;

  @override
  void shown() => _asks ? super.shown() : null;
}
