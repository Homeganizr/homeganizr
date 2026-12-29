import 'package:flutter/widgets.dart';

import '../../design/design.dart';

/// The key at the end of a panel's form, with the room for its slab.
class PanelKey extends StatelessWidget {
  const PanelKey({super.key, required this.id, required this.label, required this.busy, required this.onPressed});

  final String id;
  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
      child: ArcadeButton(id: id, label: label, variant: ButtonVariant.primary, busy: busy, onPressed: onPressed),
    ),
  );
}
