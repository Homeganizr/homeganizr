import 'package:flutter/widgets.dart';

import '../../../core/api/server_message.dart';
import '../../../core/l10n/l10n.dart';
import 'task_draft.dart';
import 'task_form.dart';

/// What every field of the editor needs. [FormScope.of] gives it.
class FormScope extends InheritedWidget {
  const FormScope({
    super.key,
    required this.form,
    required this.draft,
    required this.today,
    required this.isNew,
    required this.send,
    required this.startRefusal,
    required super.child,
  });

  final TaskForm form;

  /// What is typed, as it would be saved.
  final Draft draft;

  /// The household's day.
  final String today;
  final bool isNew;

  /// Saves, as the Save key does.
  final VoidCallback send;

  /// What the preview says about "Last done" or the end.
  final ServerMessage? startRefusal;

  static FormScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FormScope>()!;

  bool get busy => form.busy;

  FocusNode node(EditorField field) => form.problem.node(field);

  /// Enter in a field. Flutter takes the focus away at that key; a browser does not.
  void sendFrom(EditorField field) {
    node(field).requestFocus();
    send();
  }

  /// What is said at a field.
  String? problem(BuildContext context, EditorField field) {
    final refused = startRefusal?.field == 'afterCompletion.end' ? EditorField.end : EditorField.lastDone;
    return form.problem.at(field) ??
        (field == EditorField.lastDone && draft.isLastDoneLate(today)
            ? context.l10n.screensEditorNoteLastDone
            : null) ??
        (field == refused ? startRefusal?.text : null);
  }

  @override
  bool updateShouldNotify(FormScope old) => true;
}
