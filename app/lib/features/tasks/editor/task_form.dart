import 'package:flutter/foundation.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/form/form_problem.dart';
import '../../../core/household/place_tree.dart';
import '../../../design/once_guard.dart';
import 'task_draft.dart';

/// The parts of the form that a note can stand at.
enum EditorField { title, notes, date, time, every, firstDue, lastDone, end, weekdays, day, from, rule, person, place }

/// The form of the editor while it is open: what is typed, the one thing that is wrong in it, and the save on its way.
///
/// It is filled once. Nothing that is read later goes into it, so nothing typed is ever replaced.
class TaskForm extends ChangeNotifier {
  TaskForm(this._typed) {
    problem.addListener(notifyListeners);
    saving.addListener(notifyListeners);
  }

  final problem = FormProblem(EditorField.values);
  final saving = OnceGuard();
  Draft _typed;

  /// The member chose the place here. Until then the form shows the one that the server has.
  bool get placeChosen => _placeChosen;
  bool _placeChosen = false;

  /// The form is read-only while a save is on its way. A letter typed before the fields show that is on screen, so it is
  /// kept here too: after a refusal, the next save sends what the fields hold.
  bool get busy => saving.busy;

  /// What was typed, as it is to be shown and saved now. A person or a place that is gone meanwhile is Nobody or No
  /// place. [task] is the task as it was last read.
  Draft draft({required List<ListedMember> members, required PlaceTree places, TaskDetail? task}) {
    final place = places.find(_placeChosen || task == null ? _typed.placeId : task.placeId ?? '');
    return _typed.copyWith(
      assigneeId: members.any((member) => member.id == _typed.assigneeId) ? _typed.assigneeId : '',
      placeId: place == null || place.parentId == null ? '' : place.id,
    );
  }

  /// Changes the form. [edit] is given what is typed now, not what the screen last drew. The note at a part that it changes goes.
  void change(Draft Function(Draft draft) edit) {
    final before = _typed;
    _typed = edit(before).after(before);
    if (_typed == before) return;
    _answers(before, _typed).forEach(problem.changed);
    notifyListeners();
  }

  void choosePlace(String placeId) {
    _placeChosen = true;
    _typed = _typed.copyWith(placeId: placeId);
    problem.changed(EditorField.place);
    notifyListeners();
  }

  @override
  void dispose() {
    problem.dispose();
    saving.dispose();
    super.dispose();
  }
}

/// The parts whose note goes with this change. The server reads some of them together: the first due date and the end
/// answer for each other, and a calendar rule is read as a whole.
Set<EditorField> _answers(Draft before, Draft now) {
  bool changed(List<Object> Function(Draft draft) parts) => !listEquals(parts(before), parts(now));
  return {
    if (before.title != now.title) EditorField.title,
    if (before.notes != now.notes) EditorField.notes,
    if (changed((d) => [d.date, d.mode])) EditorField.date,
    if (changed((d) => [d.timeOfDay, d.hasTime, d.mode, d.kind])) EditorField.time,
    if (changed((d) => [d.every, d.unit])) ...{
      EditorField.every,
      if (now.usesLastDone) ...{EditorField.lastDone, EditorField.end},
    },
    if (changed((d) => [d.firstDue, d.endDate])) ...{EditorField.firstDue, EditorField.end},
    if (changed((d) => [d.afterStart, d.lastDone])) ...{EditorField.firstDue, EditorField.lastDone, EditorField.end},
    if (before.hasEnd != now.hasEnd) EditorField.end,
    if (!setEquals(before.chosenDays, now.chosenDays) ||
        changed((d) => [d.calEvery, d.calUnit, d.pattern, d.day, d.ordinal, d.weekday])) ...{
      EditorField.every,
      EditorField.weekdays,
      EditorField.day,
      EditorField.rule,
      EditorField.end,
    },
    if (changed((d) => [d.calFrom, d.endDate])) ...{EditorField.from, EditorField.end, EditorField.rule},
    if (before.kind != now.kind) ...{
      EditorField.date,
      EditorField.every,
      EditorField.firstDue,
      EditorField.lastDone,
      EditorField.end,
      EditorField.weekdays,
      EditorField.day,
      EditorField.from,
      EditorField.rule,
    },
    if (before.assigneeId != now.assigneeId) EditorField.person,
  };
}
