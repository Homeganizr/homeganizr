import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/pressable.dart';
import '../theme.dart';
import '../tokens.dart';
import 'choice_keys.dart';
import 'segmented_control.dart' show latchedLook;

@immutable
class OptionCard {
  const OptionCard(this.value, {required this.title, required this.text, this.preview});

  final String value;

  /// The name of the choice.
  final String title;

  /// One line that says what choosing it means.
  final String text;
  final PreviewState? preview;
}

/// Cards to choose one thing from, each with a lamp, a title and a line of explanation. A radio group: arrow keys move
/// the choice. The chosen card is latched down and lit. Side by side from 640px, one under the other below.
class OptionCards extends StatefulWidget {
  const OptionCards({
    super.key,
    required this.id,
    required this.legend,
    required this.options,
    required this.value,
    required this.onChanged,
    this.busy = false,
    this.reselect = false,
  });

  /// Its name for tests: `choice.<id>`, and `choice.<id>.<value>` for each card.
  final String id;

  /// Names the group for a screen reader. It is not shown.
  final String legend;
  final List<OptionCard> options;
  final String? value;
  final ValueChanged<String> onChanged;

  /// A request about it is on its way: the chosen card stays lit and the others cannot be chosen.
  final bool busy;

  /// A press on the chosen card calls [onChanged] too, when a press means something even if it changes nothing.
  final bool reselect;

  @override
  State<OptionCards> createState() => _OptionCardsState();
}

class _OptionCardsState extends State<OptionCards> {
  final _keys = ChoiceKeys();

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  void _choose(String value) {
    if (!widget.busy && (widget.reselect || value != widget.value)) widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final open = [
      for (final option in widget.options)
        if (option.preview == null) option.value,
    ];
    final stop = ChoiceKeys.tabStop(open, widget.value);
    final cards = [for (final option in widget.options) _card(context, option, open, stop)];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'choice.${widget.id}',
      role: SemanticsRole.radioGroup,
      label: widget.legend,
      child: Padding(
        padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
        child: context.isWide
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: ArcadeSpace.s3,
                  children: [for (final card in cards) Expanded(child: card)],
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: ArcadeSpace.s3,
                children: cards,
              ),
      ),
    );
  }

  Widget _card(BuildContext context, OptionCard option, List<String> open, String? stop) {
    final colors = context.colors;
    final type = context.type;
    final on = option.value == widget.value;
    final off = widget.busy && !on;
    return Pressable(
      onPressed: () => _choose(option.value),
      busy: widget.busy,
      keys: PressKeys.toggle,
      focusNode: _keys.nodeOf(option.value),
      skipTraversal: option.value != stop,
      preview: option.preview,
      onKey: widget.busy ? null : (event) => _keys.onKey(event, option.value, open, _choose),
      semantics: (onTap) => SemanticsProperties(
        identifier: 'choice.${widget.id}.${option.value}',
        label: '${option.title} ${option.text}',
        checked: on,
        inMutuallyExclusiveGroup: true,
        enabled: !widget.busy,
        onTap: onTap,
      ),
      builder: (context, state) => Face(
        look: latchedLook(colors, state, on: on, off: off),
        ringed: state.focused,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Face(
                    look: FaceLook(
                      face: on ? colors.stateLit : colors.surfaceWell,
                      edge: on ? colors.stateLit : colors.textFaint,
                      radius: 0,
                      shadows: [if (on) CssShadow.glow(colors.stateGlow)],
                    ),
                    motion: const FaceMotion(shadows: Duration.zero),
                    child: const SizedBox.square(dimension: 8),
                  ),
                ),
                Expanded(
                  child: ArcadeText(
                    option.title,
                    style: type.display(
                      14,
                      height: 1.2,
                      color: off
                          ? colors.textOff
                          : on
                          ? colors.stateLit
                          : null,
                    ),
                  ),
                ),
              ],
            ),
            ArcadeText(option.text, style: type.text(14, height: 1.4, color: off ? colors.textOff : colors.textDim)),
          ],
        ),
      ),
    );
  }
}
