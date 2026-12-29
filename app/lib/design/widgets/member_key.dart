import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/pressable.dart';
import '../theme.dart';
import '../tokens.dart';
import 'chip.dart';

/// A small square key with a member's initial in their colour. It leads to a screen: the one of the screen that is open
/// is held down and lit.
class MemberKey extends StatelessWidget {
  const MemberKey(
    this.name, {
    super.key,
    required this.id,
    required this.color,
    required this.label,
    required this.url,
    required this.onPressed,
    this.current = false,
    this.preview,
  });

  final String name;

  /// Its name for tests: `link.<id>`.
  final String id;
  final MemberColor color;

  /// What a screen reader says.
  final String label;
  final String url;
  final VoidCallback onPressed;
  final bool current;
  final PreviewState? preview;

  /// The room that it takes, with its slab.
  static const double size = 44;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const depth = ArcadeDepth.sm;
    return Pressable(
      onPressed: onPressed,
      keys: PressKeys.link,
      preview: preview,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'link.$id',
        label: label,
        link: true,
        linkUrl: Uri.parse(url),
        selected: current ? true : null,
        onTap: onTap,
      ),
      builder: (context, state) {
        final isDown = current || state.pressed;
        return SizedBox.square(
          dimension: size,
          child: Align(
            alignment: Alignment.topLeft,
            child: Face(
              look: FaceLook(
                face: color.of(colors),
                edge: current ? colors.stateLit : colors.borderKey,
                shift: isDown
                    ? const Offset(depth, depth)
                    : state.hovered
                    ? const Offset(-1, -1)
                    : Offset.zero,
                shadows: current
                    ? [CssShadow.glow(colors.stateGlow)]
                    : [CssShadow.slab(isDown ? 0 : depth + (state.hovered ? 1 : 0), colors.keySlab)],
              ),
              ringed: state.focused,
              // Two edges of 2px.
              child: SizedBox.square(
                dimension: size - depth - 4,
                child: Center(
                  // The square has a fixed size, and the name stands beside it or on the screen that it opens.
                  child: MediaQuery.withNoTextScaling(
                    child: ArcadeText(initialOf(name), style: context.type.display(17, color: colors.textOnLit)),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
