import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../../core/household/place_tree.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../things/place_picker/place_picker.dart';

/// Where a task is: a key with the path of the place, or "No place", which opens the place choice. The empty id stands
/// for no place; in the choice, that is Home.
class PlaceField extends StatefulWidget {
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
  State<PlaceField> createState() => _PlaceFieldState();
}

class _PlaceFieldState extends State<PlaceField> {
  /// Two quick presses open one sheet.
  bool _isOpen = false;

  Future<void> _choose() async {
    if (_isOpen) return;
    _isOpen = true;
    final texts = context.l10n;
    final chosen = await showPlacePicker(
      context,
      title: texts.pickerChooseTitle,
      start: widget.value.isEmpty ? null : widget.value,
      confirmLabel: (here) => here.parentId == null ? texts.chipNoPlace : texts.pickerChooseHere,
    );
    _isOpen = false;
    if (chosen == null || !mounted) return;
    widget.onChanged(chosen.parentId == null ? '' : chosen.id);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final colors = context.colors;
    final PlaceField(:places, :value, :busy) = widget;
    final words = value.isEmpty ? texts.chipNoPlace : pathText(places.pathTo(value).map((step) => step.name));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        ExcludeSemantics(child: ArcadeText(texts.screensEditorPlace, style: context.type.fieldLabel)),
        Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: Pressable(
            onPressed: () => unawaited(_choose()),
            busy: busy,
            focusNode: widget.focusNode,
            semantics: (onTap) => SemanticsProperties(
              identifier: 'button.place',
              label: '${texts.screensEditorPlace} $words',
              button: true,
              enabled: !busy,
              onTap: onTap,
            ),
            builder: (context, state) {
              const down = Offset(ArcadeDepth.md, ArcadeDepth.md);
              return Face(
                look: busy
                    ? FaceLook(face: colors.surfaceCard, edge: colors.borderLine, shift: down)
                    : FaceLook(
                        face: colors.surfaceKey,
                        edge: colors.borderKey,
                        shift: state.pressed
                            ? down
                            : state.hovered
                            ? const Offset(-1, -1)
                            : Offset.zero,
                        shadows: state.pressed
                            ? [CssShadow.slab(0, colors.keySlab)]
                            : [
                                CssShadow.bevel(colors.keyBevel),
                                CssShadow.slab(state.hovered ? ArcadeDepth.md + 1 : ArcadeDepth.md, colors.keySlab),
                              ],
                      ),
                ringed: state.focused,
                minHeight: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                // A path wraps, however long it is.
                child: Align(
                  alignment: Alignment.centerLeft,
                  heightFactor: 1,
                  child: ArcadeText(
                    words,
                    style: context.type.bodyStrong.copyWith(height: 1.25, color: busy ? colors.textOff : null),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
