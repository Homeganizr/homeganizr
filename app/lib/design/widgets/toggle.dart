import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/pressable.dart';
import '../theme.dart';
import '../tokens.dart';

/// A raised block riding in a sunk track. On: it slides right and the track lights magenta.
class ArcadeToggle extends StatelessWidget {
  const ArcadeToggle({
    super.key,
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.busy = false,
    this.dimmed = false,
    this.hint,
    this.focusNode,
    this.preview,
  });

  /// Its name for tests: `toggle.<id>`.
  final String id;
  final String label;
  final bool value;

  /// Null: disabled.
  final ValueChanged<bool>? onChanged;

  /// Its request is on its way: it does not press and its words dim; the state stays lit.
  final bool busy;

  /// It has no effect now, because something above it is off. It keeps its state and still presses, but does not light.
  final bool dimmed;

  /// Read after the label: why it cannot be pressed, or what went wrong with it.
  final String? hint;
  final FocusNode? focusNode;
  final PreviewState? preview;

  static const double _travel = 29;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disabled = onChanged == null;
    final lit = value && !dimmed;
    return Pressable(
      onPressed: disabled ? null : () => onChanged!(!value),
      busy: busy,
      keys: PressKeys.toggle,
      focusNode: focusNode,
      preview: preview,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'toggle.$id',
        label: label,
        hint: hint,
        toggled: value,
        enabled: !disabled && !busy,
        onTap: onTap,
      ),
      builder: (context, state) {
        final down = disabled || state.pressed ? ArcadeDepth.sm : 0.0;
        final slab = value ? colors.actionSlab : colors.borderKey;
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: ArcadeSpace.s3,
            children: [
              Face(
                look: FaceLook(
                  face: colors.surfaceWell,
                  edge: disabled
                      ? colors.borderLine
                      : lit
                      ? colors.actionFace
                      : value
                      ? colors.borderLine
                      : colors.borderKey,
                  shadows: [if (lit) CssShadow.glow(colors.actionGlow)],
                ),
                motion: const FaceMotion(edge: ArcadeMotion.press, curve: Curves.ease),
                ringed: state.focused,
                child: SizedBox(
                  width: 60,
                  height: 28,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Face(
                        look: FaceLook(
                          face: disabled || (value && dimmed)
                              ? colors.borderLine
                              : value
                              ? colors.actionFace
                              : colors.textDim,
                          edge: colors.none,
                          edgeWidth: 0,
                          shift: Offset((value ? _travel : 0) + down, down),
                          shadows: disabled || (value && dimmed)
                              ? const []
                              : [CssShadow.slab(ArcadeDepth.sm - down, slab)],
                        ),
                        motion: const FaceMotion(shift: ArcadeMotion.thumb, colors: ArcadeMotion.press),
                        child: const SizedBox(width: 24, height: 20),
                      ),
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ArcadeText(
                  label,
                  style: context.type.bodyStrong.copyWith(
                    color: disabled || dimmed
                        ? colors.textOff
                        : busy
                        ? colors.textDim
                        : null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
