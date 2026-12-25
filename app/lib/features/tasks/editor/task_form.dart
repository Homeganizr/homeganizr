import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show TextEditingController;

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/form/form_problem.dart';
import '../../../core/household/place_tree.dart';
import '../../../design/design.dart';
import 'task_draft.dart';

/// The parts of the form that a note can stand at.
enum EditorField { title, notes, date, time, every, firstDue, lastDone, end, weekdays, day, from, rule, person, place }

/// The form of the editor while it is open: what is typed, the one thing that is wrong in it, and the save on its way.
///
/// What the member typed is never replaced. Every other field follows the task when it changes elsewhere: see [follow].
class TaskForm extends ChangeNotifier {
  TaskForm(this._typed) : _base = _typed {
    problem.addListener(notifyListeners);
    saving.addListener(notifyListeners);
  }

  final problem = FormProblem(EditorField.values);
  final saving = OnceGuard();
  Draft _typed;

  /// The task as the form last took it from the server: what differs from it is the member's.
  Draft _base;

  late final title = TextEditingController(text: _typed.title);
  late final notes = TextEditingController(text: _typed.notes);

  /// The member chose the place here. Until then the form shows the one that the server has.
  bool get placeChosen => _placeChosen;
  bool _placeChosen = false;

  /// The form is read-only while a save is on its way. A letter typed before the fields show that is on screen, so it is
  /// kept here too: after a refusal, the next save sends what the fields hold.
  bool get busy => saving.busy;

  /// Takes the task as it was last read. It may be called while the screen is built, because only the fields of the
  /// form, which are built after it, listen to the text controllers.
  void follow(Draft theirs) {
    if (theirs == _base) return;
    final before = _typed;
    _typed = before.merged(base: _base, theirs: theirs, placeChosen: _placeChosen);
    _base = theirs;
    if (title.text != _typed.title) title.text = _typed.title;
    if (notes.text != _typed.notes) notes.text = _typed.notes;
    _answers(before, _typed).forEach(problem.changed);
  }

  /// What was typed, as it is to be shown and saved now. A person or a place that is gone meanwhile is Nobody or No
  /// place.
  Draft draft({required List<ListedMember> members, required PlaceTree places}) {
    final place = places.find(_typed.placeId);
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
    title.dispose();
    notes.dispose();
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
