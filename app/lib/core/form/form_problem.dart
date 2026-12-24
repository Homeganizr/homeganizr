import 'dart:async';

import 'package:flutter/widgets.dart';

/// Gives the focus back to the field [node], which has lost it at Enter. Never after an answer: that is
/// [focusWhenAnswered].
///
/// One turn of the event loop later. A browser takes the focus from a field that it has just left on such a turn, also
/// when the field has it back by then: after a quick press on Save, nothing could be typed in it.
void focusAtEnter(FocusNode node) => Timer.run(node.requestFocus);

/// Moves the focus to the field [node] after an answer, at the end of a frame. While a form sends, its fields are
/// read-only, and in a browser a field that has the focus before it is built again stays read-only.
///
/// A form that has gone meanwhile is left alone: the node of a field that is not on the page takes no focus.
void focusWhenAnswered(FocusNode node) => Timer.run(() async {
  await WidgetsBinding.instance.endOfFrame;
  node.requestFocus();
});

/// The one thing that is wrong in a form now, and a focus node for each of its fields.
///
/// ```dart
/// enum _Field { name, notes }
/// final _problem = FormProblem(_Field.values);
/// ```
///
/// Keep it in the state of the form, and build the form below a `ListenableBuilder` on it.
class FormProblem<F extends Enum> extends ChangeNotifier {
  FormProblem(List<F> fields) : _nodes = {for (final field in fields) field: FocusNode()};

  final Map<F, FocusNode> _nodes;
  F? _field;
  String? _words;

  FocusNode node(F field) => _nodes[field]!;

  /// The words for the field's `error`, or null.
  String? at(F field) => _field == field ? _words : null;

  /// The words that belong to no field: they stand in the note by the Save key.
  String? get general => _field == null ? _words : null;

  /// Says [words] at [field] and moves the focus there. Without a field, the focus stays. It also stays with [moveFocus]
  /// false: for an answer that comes when the person has gone on to something else.
  void show(String words, [F? field, bool moveFocus = true]) {
    _words = words;
    _field = field;
    notifyListeners();
    if (field != null && moveFocus) focusAfterAnswer(field);
  }

  /// The field was changed: what was said about it goes.
  void changed(F field) {
    if (_field == field) clear();
  }

  /// At the next action.
  void clear() {
    if (_words == null) return;
    _words = null;
    _field = null;
    notifyListeners();
  }

  /// At Enter in [field]: see [focusAtEnter]. Never after an answer.
  void focus(F field) => focusAtEnter(node(field));

  /// After an answer: see [focusWhenAnswered].
  void focusAfterAnswer(F field) => focusWhenAnswered(node(field));

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }
}
