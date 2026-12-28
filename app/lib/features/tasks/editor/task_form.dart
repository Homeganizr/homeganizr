import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show TextEditingController;

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/form/form_problem.dart';
import '../../../core/household/place_tree.dart';
import '../../../design/design.dart';
import 'task_draft.dart';

/// The parts of the form that a note can stand at.
enum EditorField {
  title,
  notes,
  date,
  time,
  every,
  firstDue,
  lastDone,
  end,
  weekdays,
  day,
  from,
  rule,
  person,
  places,
  steps,
  items,
}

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

  /// The line that adds a step.
  final newStep = TextEditingController();
  int _newSteps = 0;

  /// The steps as they are now, not as the screen last drew them.
  List<DraftStep> get steps => _typed.steps;

  /// The step that the note at the steps is about. Null: it is about all of them.
  String? get wrongStep => _wrongStep;
  String? _wrongStep;

  /// The member changed the places here. Until then the form shows those that the server has, and the save says nothing
  /// about them.
  bool get placesChosen => !_typed.hasPlacesOf(_base);

  /// The member changed the steps. Until then, the save says nothing about them.
  bool get stepsChosen => !_typed.hasStepsOf(_base);

  /// The member changed which items the task needs. Until then, the save says nothing about them.
  bool get itemsChosen => !_typed.hasItemsOf(_base);

  /// What was last read of each item that the form has named, for its row until the item is read itself.
  Map<String, LocatedItem> get knownItems => _knownItems;
  final _knownItems = <String, LocatedItem>{};

  /// The form is read-only while a save is on its way. A letter typed before the fields show that is on screen, so it is
  /// kept here too: after a refusal, the next save sends what the fields hold.
  bool get busy => saving.busy;

  /// Takes the task as it was last read, with its [items]. It may be called while the screen is built, because only the fields of the
  /// form, which are built after it, listen to the text controllers.
  void follow(Draft theirs, List<LocatedItem> items) {
    for (final item in items) {
      _knownItems[item.id] = item;
    }
    if (theirs == _base) return;
    final before = _typed;
    _typed = before.merged(base: _base, theirs: theirs);
    _base = theirs;
    if (title.text != _typed.title) title.text = _typed.title;
    if (notes.text != _typed.notes) notes.text = _typed.notes;
    _answers(before, _typed).forEach(problem.changed);
  }

  /// What was typed, as it is to be shown and saved now. A person who is gone meanwhile is Nobody,
  /// and a place that is gone is left out.
  Draft draft({required List<ListedMember> members, required PlaceTree places}) {
    return _typed.copyWith(
      assigneeId: members.any((member) => member.id == _typed.assigneeId) ? _typed.assigneeId : '',
      placeIds: [
        for (final id in _typed.placeIds)
          if (places.find(id)?.parentId != null) id,
      ],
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

  /// Nothing changes when the place is there already. [shown] is what the form shows: a place that is gone goes for good.
  void addPlace(String id, {required List<String> shown}) {
    if (!shown.contains(id)) _setPlaces([...shown, id]);
  }

  void removePlace(String id) => _setPlaces([
    for (final one in _typed.placeIds)
      if (one != id) one,
  ]);

  void _setPlaces(List<String> ids) {
    _typed = _typed.copyWith(placeIds: ids);
    problem.changed(EditorField.places);
    notifyListeners();
  }

  /// Puts what is in the line [newStep] after the other steps, and empties the line. False: there is nothing in it, or the
  /// task has as many steps as it can.
  bool addStep() {
    final text = newStep.text.trim();
    if (text.isEmpty || steps.length >= taskStepsLimit) return false;
    newStep.clear();
    _setSteps([...steps, (key: 'added.${_newSteps++}', id: null, text: text)]);
    return true;
  }

  void writeStep(String key, String text) =>
      _setSteps([for (final step in steps) step.key == key ? (key: key, id: step.id, text: text) : step]);

  void removeStep(String key) => _setSteps([
    for (final step in steps)
      if (step.key != key) step,
  ]);

  /// [keys] are those of all the steps.
  void orderSteps(List<String> keys) => _setSteps([for (final key in keys) ...steps.where((step) => step.key == key)]);

  void _setSteps(List<DraftStep> steps) {
    _typed = _typed.copyWith(steps: steps);
    problem.changed(EditorField.steps);
    notifyListeners();
  }

  /// Says [words] at a step, or at all of them.
  void showStepProblem(String words, [String? key]) {
    _wrongStep = key;
    problem.show(words, EditorField.steps);
  }

  /// Nothing changes when the item is there already, or when the task holds as many as it can.
  void addItem(LocatedItem item, {required int limit}) {
    final ids = _typed.itemIds;
    if (ids.contains(item.id) || ids.length >= limit) return;
    _knownItems[item.id] = item;
    _setItems([...ids, item.id]);
  }

  void removeItem(String id) => _setItems(_without(id));

  /// Somebody deleted it. A note at the items stays: it can be the answer to a save that named this one.
  void itemGone(String id) {
    _typed = _typed.copyWith(itemIds: _without(id));
    notifyListeners();
  }

  List<String> _without(String id) => [
    for (final one in _typed.itemIds)
      if (one != id) one,
  ];

  void _setItems(List<String> ids) {
    _typed = _typed.copyWith(itemIds: ids);
    problem.changed(EditorField.items);
    notifyListeners();
  }

  @override
  void dispose() {
    problem.dispose();
    saving.dispose();
    title.dispose();
    notes.dispose();
    newStep.dispose();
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
    if (!before.hasPlacesOf(now)) EditorField.places,
    if (!before.hasStepsOf(now)) EditorField.steps,
    if (!before.hasItemsOf(now)) EditorField.items,
  };
}
