import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/form/form_problem.dart';
import '../../../core/household/place_tree.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import 'place_rules.dart';
import 'place_words.dart';
import 'place_writes.dart';

enum _Field { name }

/// Renames a place, on its page. While the new name is being saved, the form cannot be changed or closed.
class RenamePlaceForm extends ConsumerStatefulWidget {
  const RenamePlaceForm({super.key, required this.place, required this.parentName, required this.onClose});

  final Place place;

  /// The name of the place that holds it. Empty for Home, which has no neighbour with a name to clash with.
  final String parentName;
  final VoidCallback onClose;

  @override
  ConsumerState<RenamePlaceForm> createState() => _RenamePlaceFormState();
}

class _RenamePlaceFormState extends ConsumerState<RenamePlaceForm> {
  late final _name = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.place.name,
      selection: TextSelection(baseOffset: 0, extentOffset: widget.place.name.length),
    ),
  );
  final _problem = FormProblem(_Field.values);
  final _saving = OnceGuard();

  @override
  void initState() {
    super.initState();
    // Not `autofocus`: the key that opened the form has the focus until this frame ends, and then hands it to the page.
    // Whatever has the focus: the member has just asked for this form.
    moveKeyboard(_problem.node(_Field.name), scope: FocusManager.instance.rootScope);
  }

  @override
  void dispose() {
    _name.dispose();
    _problem.dispose();
    _saving.dispose();
    super.dispose();
  }

  void _close() {
    if (!_saving.busy) widget.onClose();
  }

  Future<void> _save() async {
    var close = false;
    await _saving.run(() async {
      _problem.clear();
      if (!fitsPlaceName(_name.text)) return _problem.show(context.l10n.placesNoteInvalid, _Field.name);
      final name = cleanPlaceName(_name.text);
      if (name == widget.place.name) {
        close = true;
        return;
      }
      final outcome = await ref.read(placeWritesProvider).rename(widget.place.id, name);
      if (!mounted) return;
      switch (outcome) {
        case Done():
          announce(context.l10n.placesRenamed(name: name));
          close = true;
        // Somebody deleted it: the page says so once the places are read.
        case Refused(code: 'place_not_found'):
          close = true;
        case Refused():
          _problem.show(placeNameRefusal(context.l10n, outcome, parent: widget.parentName), _Field.name);
        case Dropped():
      }
    });
    if (close && mounted) widget.onClose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _close();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _onKey,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Face(
          look: FaceLook(face: colors.surfaceCard, edge: colors.stateSlab),
          padding: const EdgeInsets.all(ArcadeSpace.s3),
          child: ListenableBuilder(
            listenable: Listenable.merge([_problem, _saving]),
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                ArcadeTextInput(
                  id: 'place.name',
                  label: texts.placesNameLabel,
                  controller: _name,
                  focusNode: _problem.node(_Field.name),
                  error: _problem.at(_Field.name),
                  busy: _saving.busy,
                  onChanged: (_) => _problem.changed(_Field.name),
                  onSubmitted: (_) {
                    // Flutter takes the focus away at Enter.
                    _problem.focus(_Field.name);
                    unawaited(_save());
                  },
                ),
                Padding(
                  padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      ArcadeButton(
                        id: 'place.save',
                        label: texts.placesSaveKey,
                        variant: ButtonVariant.primary,
                        size: ButtonSize.sm,
                        busy: _saving.busy,
                        onPressed: () => unawaited(_save()),
                      ),
                      ArcadeButton(
                        id: 'place.cancel',
                        label: texts.placesCancelKey,
                        size: ButtonSize.sm,
                        busy: _saving.busy,
                        onPressed: _close,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
