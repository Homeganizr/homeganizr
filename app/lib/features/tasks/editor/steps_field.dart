import 'package:flutter/services.dart' show TextCapitalization;
import 'package:flutter/widgets.dart';

import '../../../core/form/form_problem.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import '../../things/items/row_focus.dart';
import 'form_scope.dart';
import 'task_draft.dart';
import 'task_form.dart';

/// The steps of a task, one line each: the member writes them, moves them by their handle and removes them, and the line
/// under them adds one. All of that waits for Save.
///
/// The box of a step that the task has ticks it for the task's open occurrence. That does not wait for Save.
class StepsField extends StatefulWidget {
  const StepsField({super.key, required this.ticked, required this.onTick, required this.tickNote});

  /// The steps that can be ticked, by id, and whether each is. Null: the task has nothing open to tick them for.
  final Map<String, bool>? ticked;
  final void Function(String id, bool ticked) onTick;

  /// Why the last tick was not saved.
  final String? tickNote;

  @override
  State<StepsField> createState() => _StepsFieldState();
}

class _StepsFieldState extends State<StepsField> {
  final _place = FocusPlace.placeNode('the steps of a task');
  final _add = FocusNode(debugLabel: 'add a step');
  final _lines = <String, FocusNode>{};
  late final TaskForm _form = FormScope.of(context).form;
  bool _listens = false;

  /// Takes the focus for a note about the steps.
  FocusNode get _noted => _form.problem.node(EditorField.steps);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_listens) return;
    _listens = true;
    _noted.addListener(_pass);
  }

  @override
  void dispose() {
    _noted.removeListener(_pass);
    _place.dispose();
    _add.dispose();
    for (final node in _lines.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _pass() {
    if (_noted.hasPrimaryFocus) (_lines[_form.wrongStep] ?? _add).requestFocus();
  }

  FocusNode _line(String key) => _lines.putIfAbsent(key, () => FocusNode(debugLabel: 'step'));

  void _addStep() {
    final text = _form.newStep.text.trim();
    // Flutter takes the focus away at Enter. The next step can be written at once.
    focusAtEnter(_add);
    if (_form.addStep()) announce(context.l10n.screensEditorStepsAdded(name: text));
  }

  void _remove(DraftStep step, String name) {
    final last = _form.steps.length == 1;
    final held = _place.hasFocus;
    _form.removeStep(step.key);
    announce(context.l10n.screensEditorStepsRemoved(name: name));
    // Between two rows, RowFocus moves the focus.
    if (last && held) moveKeyboard(_add, scope: _place);
  }

  /// Enter goes on to the next line, as in a list on paper.
  void _next(String key) {
    final keys = [for (final step in _form.steps) step.key];
    final next = keys.elementAtOrNull(keys.indexOf(key) + 1);
    focusAtEnter(next == null ? _add : _line(next));
  }

  void _order(List<String>? order, String moved) {
    if (order == null) return;
    final steps = _form.steps;
    final from = steps.indexWhere((step) => step.key == moved);
    final name = _name(context.l10n, steps[from], from);
    _form.orderSteps(order);
    announce(context.l10n.placesOrdered(name: name, position: '${order.indexOf(moved) + 1}', total: '${order.length}'));
    // A key can take the row out of the window.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusManager.instance.primaryFocus?.context?.findRenderObject()?.showOnScreen();
    });
  }

  List<String> get _keys => [for (final step in _form.steps) step.key];

  static String _name(AppLocalizations texts, DraftStep step, int at) {
    final text = step.text.trim();
    return text.isEmpty ? texts.screensEditorStepsName(position: '${at + 1}') : text;
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final scope = FormScope.of(context);
    final steps = scope.draft.steps;
    final isFull = steps.length >= taskStepsLimit;
    final keys = {for (final step in steps) step.key};
    _lines.removeWhere((key, node) {
      if (keys.contains(key)) return false;
      // The field that has it is still there until this frame ends.
      WidgetsBinding.instance.addPostFrameCallback((_) => node.dispose());
      return true;
    });
    final problem = scope.problem(context, EditorField.steps);
    return FocusPlace(
      node: _place,
      child: Focus(
        focusNode: _noted,
        skipTraversal: true,
        includeSemantics: false,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          identifier: 'section.task-steps',
          label: texts.screensEditorSteps,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(child: ArcadeText(texts.screensEditorSteps, style: context.type.fieldLabel)),
              const SizedBox(height: 6),
              RowFocus(
                rows: [for (final step in steps) step.key],
                // Only a saved step has a box.
                fromEnd: true,
                child: Padding(
                  padding: EdgeInsets.only(bottom: steps.isEmpty ? 0 : ArcadeSpace.s3),
                  child: SortableList(
                    items: [...steps.indexed],
                    idOf: (line) => line.$2.key,
                    handleLabel: (line) => texts.placesHandleName(name: _name(texts, line.$2, line.$1)),
                    handleHint: texts.screensEditorStepsHandleHelp,
                    onMove: (line, move) => _order(keyOrder(_keys, line.$2.key, move), line.$2.key),
                    onDrop: (seen, moved, target) => _order(dropOrder(seen, _keys, moved, target), moved),
                    row: (line, handle, {required lifted}) => _row(scope, line.$2, line.$1, handle, lifted: lifted),
                  ),
                ),
              ),
              ArcadeTextInput(
                id: 'step.new',
                label: texts.screensEditorStepsAddLabel,
                hideLabel: true,
                placeholder: texts.screensEditorStepsAddLabel,
                textCapitalization: TextCapitalization.sentences,
                controller: _form.newStep,
                focusNode: _add,
                // Full, it is off but keeps the focus.
                busy: scope.busy || isFull,
                error: _form.wrongStep == null ? problem : null,
                onChanged: (_) => _form.problem.changed(EditorField.steps),
                onSubmitted: (_) => _addStep(),
                action: ArcadeButton(
                  id: 'steps.add',
                  label: '+',
                  semanticLabel: texts.screensEditorStepsAddLabel,
                  variant: ButtonVariant.secondary,
                  size: ButtonSize.sm,
                  square: true,
                  busy: scope.busy || isFull,
                  onPressed: _addStep,
                ),
              ),
              NoteRegion(
                id: 'steps.full',
                gap: 6,
                child: isFull ? Note(texts.screensEditorStepsFull, look: NoteLook.line) : null,
              ),
              NoteRegion(
                id: 'steps.tick',
                gap: 6,
                child: switch (widget.tickNote) {
                  final words? => Note(words, look: NoteLook.field),
                  null => null,
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(FormScope scope, DraftStep step, int at, Widget handle, {required bool lifted}) {
    final texts = context.l10n;
    final colors = context.colors;
    final name = _name(texts, step, at);
    final ticked = widget.ticked?[step.id];
    const slab = EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm);
    return RowFocusRow(
      id: step.key,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        // Not its place in the list: the web engine keeps the first name of an element.
        identifier: 'row.step.${step.key}',
        child: DecoratedBox(
          decoration: BoxDecoration(color: lifted ? colors.surfaceCard : null),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // As far down as the box beside it.
              Padding(
                padding: slab.copyWith(top: ArcadeCheckbox.inset),
                child: handle,
              ),
              if (ticked != null)
                ArcadeCheckbox(
                  id: 'step.${step.key}',
                  label: texts.screensEditorStepsDoneName(name: name),
                  checked: ticked,
                  onChanged: (ticked) => widget.onTick(step.id!, ticked),
                )
              else
                // A step that is not saved yet has no box, but its words line up with the others.
                SizedBox(width: widget.ticked == null ? ArcadeSpace.s2 : ArcadeCheckbox.extent),
              Expanded(
                child: _StepText(
                  id: 'step.${step.key}',
                  label: texts.screensEditorStepsName(position: '${at + 1}'),
                  text: step.text,
                  focusNode: _line(step.key),
                  busy: scope.busy,
                  error: _form.wrongStep == step.key ? scope.problem(context, EditorField.steps) : null,
                  onChanged: (text) => _form.writeStep(step.key, text),
                  onEnter: () => _next(step.key),
                ),
              ),
              Padding(
                padding: slab.copyWith(left: ArcadeSpace.s2),
                child: ArcadeButton(
                  id: 'step.remove.${step.key}',
                  label: texts.screensEditorItemsRemoveKey,
                  semanticLabel: texts.screensEditorStepsRemoveName(name: name),
                  icon: ArcadeIcons.clear,
                  size: ButtonSize.sm,
                  square: true,
                  tallTarget: true,
                  busy: scope.busy,
                  onPressed: () => _remove(step, name),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The words of one step. They follow [text] when the step changes elsewhere.
class _StepText extends StatefulWidget {
  const _StepText({
    required this.id,
    required this.label,
    required this.text,
    required this.focusNode,
    required this.busy,
    required this.error,
    required this.onChanged,
    required this.onEnter,
  });

  final String id;
  final String label;
  final String text;
  final FocusNode focusNode;
  final bool busy;
  final String? error;
  final ValueChanged<String> onChanged;
  final VoidCallback onEnter;

  @override
  State<_StepText> createState() => _StepTextState();
}

class _StepTextState extends State<_StepText> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void didUpdateWidget(_StepText old) {
    super.didUpdateWidget(old);
    // What is typed is in the form at once: only a change from elsewhere differs.
    if (widget.text == _text.text) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.text != _text.text) _text.text = widget.text;
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ArcadeTextInput(
    id: widget.id,
    label: widget.label,
    hideLabel: true,
    wraps: true,
    textCapitalization: TextCapitalization.sentences,
    controller: _text,
    focusNode: widget.focusNode,
    busy: widget.busy,
    error: widget.error,
    onChanged: widget.onChanged,
    onSubmitted: (_) => widget.onEnter(),
  );
}
