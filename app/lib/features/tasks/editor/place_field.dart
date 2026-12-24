import 'package:flutter/widgets.dart';

import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';

/// Where a task is: the path of the place, or "No place". The empty id stands for no place.
///
/// The place picker of the Things screens is not there yet. Until then this is a list of every path; only the inside of
/// this widget changes with it.
class PlaceField extends StatelessWidget {
  const PlaceField({
    super.key,
    required this.places,
    required this.value,
    required this.onChanged,
    this.busy = false,
    this.focusNode,
  });

  final PlaceTree places;
  final String value;
  final ValueChanged<String> onChanged;
  final bool busy;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      ExcludeSemantics(child: ArcadeText(context.l10n.screensEditorPlace, style: context.type.fieldLabel)),
      ArcadeSelect(
        id: 'place',
        label: context.l10n.screensEditorPlace,
        block: true,
        busy: busy,
        focusNode: focusNode,
        value: value,
        options: [
          SelectOption('', context.l10n.chipNoPlace),
          for (final place in places.all)
            if (place.parentId != null)
              SelectOption(place.id, places.pathTo(place.id).skip(1).map((step) => step.name).join(' › ')),
        ],
        onChanged: onChanged,
      ),
    ],
  );
}
