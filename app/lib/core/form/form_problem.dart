import 'dart:async';

import 'package:flutter/widgets.dart';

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
  bool _disposed = false;

  FocusNode node(F field) => _nodes[field]!;

  /// The words for the field's `error`, or null.
  String? at(F field) => _field == field ? _words : null;

  /// The words that belong to no field: they stand in the note by the Save key.
  String? get general => _field == null ? _words : null;

  /// Says [words] at [field] and moves the focus there. Without a field, the focus stays.
  void show(String words, [F? field]) {
    _words = words;
    _field = field;
    notifyListeners();
    if (field != null) focus(field);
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

  /// One turn of the event loop later. A browser takes the focus from a field that it has just left on such a turn, also
  /// when the field has it back by then: after a quick press on Save, nothing could be typed in it.
  void focus(F field) => Timer.run(() => _disposed ? null : node(field).requestFocus());

  @override
  void dispose() {
    _disposed = true;
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }
}
