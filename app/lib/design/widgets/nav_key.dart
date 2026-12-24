import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/pressable.dart';
import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

enum NavKeyLook {
  /// In the bottom bar of a phone: the icon over a small label.
  bar,

  /// In the rail of a computer: the icon beside a Bungee label.
  rail,
}

/// A key of the menu. The one of the screen that is open is held down and lit.
class NavKey extends StatelessWidget {
  const NavKey({
    super.key,
    required this.id,
    required this.icon,
    required this.label,
    required this.url,
    required this.onPressed,
    this.look = NavKeyLook.bar,
    this.current = false,
    this.add = false,
    this.semanticLabel,
    this.labelStyle,
  });

  /// Its name for tests: `link.nav.<id>`.
  final String id;
  final ArcadeIcons icon;
  final String label;
  final String url;
  final VoidCallback onPressed;
  final NavKeyLook look;
  final bool current;

  /// The magenta key at the thumb's end of the bar.
  final bool add;
  final String? semanticLabel;

  /// Another size for the label of the bar.
  final TextStyle? labelStyle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final narrow = context.windowWidth < ArcadeBreakpoints.narrow;
    final isBar = look == NavKeyLook.bar;
    return Pressable(
      onPressed: onPressed,
      keys: PressKeys.link,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'link.nav.$id',
        label: semanticLabel ?? label,
        link: true,
        linkUrl: Uri.parse(url),
        selected: current ? true : null,
        onTap: onTap,
      ),
      builder: (context, state) {
        const down = Offset(ArcadeDepth.md, ArcadeDepth.md);
        final edgeWidth = isBar && narrow ? 1.0 : 2.0;
        final slab = add ? colors.actionSlab : colors.keySlab;
        final ink = current
            ? colors.stateLit
            : add
            ? colors.actionLabel
            : colors.textStrong;
        final faceLook = current
            ? FaceLook(
                face: colors.surfaceWell,
                edge: colors.stateLit,
                edgeWidth: edgeWidth,
                shift: down,
                shadows: [CssShadow.glow(colors.stateGlow)],
              )
            : FaceLook(
                face: add ? colors.actionFace : colors.surfaceKey,
                edge: add ? colors.actionFace : colors.borderKey,
                edgeWidth: edgeWidth,
                shift: state.pressed
                    ? down
                    : state.hovered
                    ? const Offset(-1, -1)
                    : Offset.zero,
                shadows: state.pressed
                    ? [CssShadow.slab(0, slab)]
                    : [
                        CssShadow.bevel(add ? colors.keyBevelAction : colors.keyBevel),
                        CssShadow.slab(state.hovered ? ArcadeDepth.md + 1 : ArcadeDepth.md, slab),
                      ],
              );
        final drawn = ArcadeIcon(icon, size: add ? 20 : 18, color: ink);
        if (!isBar) {
          return Face(
            look: faceLook,
            ringed: state.focused,
            minHeight: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              spacing: 12,
              children: [
                drawn,
                Expanded(
                  child: ArcadeText(label, style: type.display(14, height: 1.3, spacing: 0.03, color: ink)),
                ),
              ],
            ),
          );
        }
        final style = labelStyle ?? type.pixel(narrow ? 9 : 10, height: 1.5, spacing: 0, bold: add);
        return Face(
          look: faceLook,
          ringed: state.focused,
          minHeight: 58,
          padding: EdgeInsets.symmetric(horizontal: narrow ? 0 : 1, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 5,
            children: [
              drawn,
              // The bar has no room for a label that grows: it gets smaller before it is cut.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: ArcadeText(label.toUpperCase(), style: style.copyWith(color: ink)),
              ),
            ],
          ),
        );
      },
    );
  }
}
