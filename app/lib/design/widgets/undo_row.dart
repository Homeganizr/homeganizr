import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/flex_wrap.dart';
import '../theme.dart';
import '../tokens.dart';
import 'button.dart';
import 'type.dart';

/// The undo state of a task row: what happened and an Undo key. Give it to a `TaskCard`, which draws its bar along the
/// card's foot. The screen owns the time after which the row leaves.
class UndoRow extends StatelessWidget {
  const UndoRow({
    super.key,
    required this.id,
    required this.text,
    required this.leaves,
    required this.undoLabel,
    required this.onUndo,
    this.semanticLabel,
    this.next,
    this.focusNode,
    this.frozenAt,
  });

  /// Its key's name for tests: `button.undo.<id>`.
  final String id;

  /// "Done" or "Discarded".
  final String text;

  /// "Leaves the list in a few seconds".
  final String leaves;
  final String undoLabel;
  final VoidCallback onUndo;

  /// Tells this row's key from another's ("Undo done: Water the plants").
  final String? semanticLabel;

  /// When the next one is, for a task that repeats ("Next one on Mon 4 Jan.").
  final String? next;

  /// For its key.
  final FocusNode? focusNode;

  /// Only for the component sheet: stops the bar at this share left, 0 to 1.
  final double? frozenAt;

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DashedRule(),
        const SizedBox(height: 12),
        FlexWrap(
          columnGap: 14,
          rowGap: 10,
          children: [
            // A long word for Undo, or large letters, take the key to a line of its own.
            FlexItem(
              basis: MediaQuery.textScalerOf(context).scale(80),
              grow: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  ArcadeText(text, style: type.bodyStrong),
                  SmallLabel(leaves),
                  if (next case final next?) ArcadeText(next, style: type.bodyDim),
                ],
              ),
            ),
            FlexItem(
              pushToEnd: true,
              child: Padding(
                padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                child: ArcadeButton(
                  id: 'undo.$id',
                  label: undoLabel,
                  semanticLabel: semanticLabel,
                  variant: ButtonVariant.secondary,
                  size: ButtonSize.sm,
                  ignoreSecondClick: true,
                  focusNode: focusNode,
                  onPressed: onUndo,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The bar that runs down over the time of Undo. With reduced motion it is not shown; the row leaves all the same.
class UndoBar extends StatefulWidget {
  const UndoBar({super.key, required this.color, this.frozenAt});

  final Color color;
  final double? frozenAt;

  @override
  State<UndoBar> createState() => _UndoBarState();
}

class _UndoBarState extends State<UndoBar> with SingleTickerProviderStateMixin {
  late final _left = AnimationController(vsync: this, duration: ArcadeMotion.undo, value: widget.frozenAt ?? 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.frozenAt != null) return;
    if (context.reducedMotion) {
      _left.stop();
    } else if (!_left.isAnimating && _left.value == 1) {
      _left.reverse().ignore();
    }
  }

  @override
  void dispose() {
    _left.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (context.reducedMotion) return const SizedBox.shrink();
    return SizedBox(
      height: 4,
      child: AnimatedBuilder(
        animation: _left,
        builder: (context, child) =>
            FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: _left.value, child: child),
        child: ColoredBox(color: widget.color),
      ),
    );
  }
}
