import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/form/form_problem.dart';
import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/write.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import 'open_branches.dart';
import 'place_rules.dart';
import 'place_words.dart';
import 'place_writes.dart';

enum _Field { name }

/// Adds a place inside [parent], a room when that is Home. It empties itself and keeps the focus, ready for the next.
class AddPlaceForm extends ConsumerStatefulWidget {
  const AddPlaceForm({super.key, required this.parent, required this.onAdded});

  final Place parent;
  final VoidCallback onAdded;

  @override
  ConsumerState<AddPlaceForm> createState() => _AddPlaceFormState();
}

class _AddPlaceFormState extends ConsumerState<AddPlaceForm> {
  final _name = TextEditingController();
  final _problem = FormProblem(_Field.values);
  final _adding = OnceGuard();
  final _place = FocusPlace.placeNode('add a place');

  @override
  void dispose() {
    _name.dispose();
    _problem.dispose();
    _adding.dispose();
    _place.dispose();
    super.dispose();
  }

  void _add() => unawaited(
    _adding.run(() async {
      final texts = context.l10n;
      final parent = widget.parent;
      _problem.clear();
      if (!fitsPlaceName(_name.text)) return _problem.show(texts.placesNoteInvalid, _Field.name);
      // Taken now: the member may have left this page when the answer comes.
      final branches = ref.read(openBranchesProvider.notifier);
      final way = ref.read(householdPlacesProvider).data?.pathTo(parent.id) ?? const <Place>[];
      final outcome = await ref.read(placeWritesProvider).add(cleanPlaceName(_name.text), parentId: parent.id);
      // The member sees the new place in the tree: the way to it opens. Home is never folded.
      if (outcome is Done) branches.open([for (final place in way.skip(1)) place.id]);
      if (!mounted) return;
      final isStillHere = keyboardStillIn(_place);
      switch (outcome) {
        case Done(:final data):
          _name.clear();
          if (isStillHere) _problem.focusAfterAnswer(_Field.name);
          widget.onAdded();
          announce(context.l10n.placesAdded(name: data.name));
        case Refused():
          _problem.show(placeNameRefusal(context.l10n, outcome, parent: parent.name), _Field.name, isStillHere);
        case Dropped():
      }
    }),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final isHome = widget.parent.parentId == null;
    return FocusPlace(
      node: _place,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: ArcadeSpace.s4, bottom: 18),
            child: DashedRule(),
          ),
          ListenableBuilder(
            listenable: Listenable.merge([_problem, _adding]),
            builder: (context, _) => ArcadeTextInput(
              id: 'place.new',
              label: isHome ? texts.placesAddRoomLabel : texts.placesAddInsideLabel,
              pixelLabel: true,
              placeholder: isHome ? texts.placesAddRoomPlaceholder : texts.placesAddInsidePlaceholder,
              controller: _name,
              focusNode: _problem.node(_Field.name),
              error: _problem.at(_Field.name),
              busy: _adding.busy,
              onChanged: (_) => _problem.changed(_Field.name),
              onSubmitted: (_) {
                // Flutter takes the focus away at Enter.
                _problem.focus(_Field.name);
                _add();
              },
              action: ArcadeButton(
                id: 'place.add',
                label: texts.placesAddKey,
                variant: ButtonVariant.secondary,
                busy: _adding.busy,
                onPressed: _add,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
