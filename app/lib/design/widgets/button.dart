import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../base/pressable.dart';
import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';

enum ButtonVariant {
  /// The one main thing to press.
  primary,
  secondary,
  quiet,

  /// Never red, never loud.
  discard,
}

enum ButtonSize { sm, md, lg }

/// A raised key. Pressing it moves it flush with the page; releasing pops it back.
///
/// The slab falls outside the key's own box. Leave room for it: [ArcadeDepth.md] to the right and below,
/// or [ArcadeDepth.sm] for a small key.
class ArcadeButton extends StatelessWidget {
  const ArcadeButton({
    super.key,
    required this.id,
    required this.label,
    required this.onPressed,
    this.variant = ButtonVariant.quiet,
    this.size = ButtonSize.md,
    this.block = false,
    this.busy = false,
    this.plus = false,
    this.icon,
    this.current = false,
    this.expanded,
    this.semanticLabel,
    this.semanticHint,
    this.focusNode,
    this.autofocus = false,
    this.ignoreSecondClick = false,
    this.tallTarget = false,
    this.square = false,
    this.preview,
  }) : linkUrl = null,
       snug = false;

  /// A link that looks and presses like a button. [url] is the address that the browser shows and can open in a new tab;
  /// [onPressed] goes there inside the app.
  const ArcadeButton.link({
    super.key,
    required this.id,
    required this.label,
    required String url,
    required this.onPressed,
    this.variant = ButtonVariant.quiet,
    this.size = ButtonSize.md,
    this.block = false,
    this.plus = false,
    this.icon,
    this.current = false,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.preview,
    this.snug = false,
  }) : linkUrl = url,
       busy = false,
       expanded = null,
       semanticHint = null,
       ignoreSecondClick = false,
       square = false,
       tallTarget = false;

  /// Its name for tests: `button.<id>`, or `link.<id>` for a link.
  final String id;
  final String label;

  /// Null: disabled.
  final VoidCallback? onPressed;
  final ButtonVariant variant;
  final ButtonSize size;

  /// Fills the width it is given.
  final bool block;

  /// Its request is on its way: it looks disabled, keeps focus and does nothing. See [OnceGuard].
  final bool busy;

  /// The plus sign of "Add task".
  final bool plus;
  final ArcadeIcons? icon;

  /// The key of the screen that is open: held down and lit.
  final bool current;

  /// For a key that opens and closes something.
  final bool? expanded;

  /// When [label] is not enough to tell this key from another ("Discard: Clean gutters").
  final String? semanticLabel;

  /// What a screen reader adds after the name of the key: something about its subject that stands beside it.
  final String? semanticHint;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool ignoreSecondClick;
  final PreviewState? preview;

  /// Makes room above and below a small key, so that a finger has 44px. The key itself stays as it is.
  final bool tallTarget;

  /// For one sign in place of a word, as the "−" and "+" beside a quantity: 40px wide, with a larger sign. Give it a
  /// [semanticLabel], and [ButtonSize.sm]. One with [expanded] is narrower, with a smaller sign. With an [icon], that is
  /// the sign, and the [label] is read but not drawn.
  final bool square;

  /// Less room beside the words: for keys that share a narrow line, so that a label stays on one line.
  final bool snug;
  final String? linkUrl;

  double get _depth => size == ButtonSize.sm ? ArcadeDepth.sm : ArcadeDepth.md;
  double get _squareWidth => expanded == null ? 40 : 36;
  double get _fontSize => switch (size) {
    _ when square && expanded == null => 18,
    ButtonSize.sm => 12,
    ButtonSize.md => 14,
    ButtonSize.lg => 16,
  };
  double get _padding => switch (size) {
    _ when square => 0,
    ButtonSize.sm => icon == null || icon == ArcadeIcons.back ? 12 : 10,
    ButtonSize.md => snug ? 10 : 18,
    ButtonSize.lg => 24,
  };
  double get _height => switch (size) {
    ButtonSize.sm => 34,
    ButtonSize.md => 44,
    ButtonSize.lg => 52,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      onPressed: onPressed,
      busy: busy,
      keys: linkUrl == null ? PressKeys.button : PressKeys.link,
      focusNode: focusNode,
      autofocus: autofocus,
      ignoreSecondClick: ignoreSecondClick,
      preview: preview,
      semantics: (onTap) => SemanticsProperties(
        identifier: '${linkUrl == null ? 'button' : 'link'}.$id',
        label: semanticLabel ?? label,
        hint: semanticHint,
        button: linkUrl == null,
        link: linkUrl != null,
        linkUrl: linkUrl == null ? null : Uri.parse(linkUrl!),
        enabled: onPressed != null && !busy,
        selected: current ? true : null,
        expanded: expanded,
        onTap: onTap,
      ),
      builder: (context, state) {
        final (face, ink) = _look(colors, state);
        final words = ArcadeText(
          label,
          // The line height shows only when a label wraps: one line is centred in the key.
          style: context.type.display(_fontSize, height: 1.3, spacing: 0.03, color: ink),
          textAlign: TextAlign.center,
          centred: true,
        );
        // The key of one sign keeps its width: beside a quantity there is no room for a wider one.
        final text = square ? MediaQuery.withClampedTextScaling(maxScaleFactor: 1.4, child: words) : words;
        final parts = [
          if (plus)
            ArcadeText('+', style: context.type.display(_fontSize * 1.25, height: 0.8, spacing: 0.024, color: ink)),
          if (icon case final icon?) ArcadeIcon(icon, size: size == ButtonSize.sm ? 14 : 16, color: ink),
        ];
        final key = Face(
          look: face,
          ringed: state.focused,
          minWidth: square ? _squareWidth : 0,
          maxWidth: square ? _squareWidth : double.infinity,
          minHeight: _height,
          padding: EdgeInsets.symmetric(horizontal: _padding),
          child: Align(
            widthFactor: block ? null : 1,
            heightFactor: 1,
            child: parts.isEmpty
                ? text
                : square
                ? parts.single
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: icon == null ? ArcadeSpace.s2 : 6,
                    children: [
                      ...parts,
                      Flexible(child: text),
                    ],
                  ),
          ),
        );
        return tallTarget
            ? Padding(
                padding: EdgeInsets.symmetric(vertical: (44 - _height) / 2),
                child: key,
              )
            : key;
      },
    );
  }

  (FaceLook, Color) _look(ArcadeColors colors, PressState state) {
    final down = Offset(_depth, _depth);
    final dashed = variant == ButtonVariant.discard;
    if (current) {
      return (
        FaceLook(
          face: colors.surfaceWell,
          edge: colors.stateLit,
          shift: down,
          shadows: [CssShadow.glow(colors.stateGlow)],
        ),
        colors.stateLit,
      );
    }
    if (onPressed == null || busy) {
      return (FaceLook(face: colors.surfaceCard, edge: colors.borderLine, dashed: dashed, shift: down), colors.textOff);
    }
    final (face, ink, edge, slab, bevel) = switch (variant) {
      ButtonVariant.primary => (
        colors.actionFace,
        colors.actionLabel,
        colors.actionFace,
        colors.actionSlab,
        colors.keyBevelAction,
      ),
      ButtonVariant.secondary => (colors.surfaceCard, colors.stateLit, colors.stateLit, colors.stateSlab, colors.none),
      ButtonVariant.quiet => (
        colors.surfaceKey,
        colors.textStrong,
        colors.borderKey,
        colors.keySlab,
        colors.keyBevelStrong,
      ),
      ButtonVariant.discard => (colors.surfacePage, colors.textDim, colors.textFaint, colors.borderLine, colors.none),
    };
    final (shift, shadows) = state.pressed
        ? (down, [CssShadow(Offset.zero, colors.none, inset: true), CssShadow.slab(0, slab)])
        : state.hovered
        ? (const Offset(-1, -1), [CssShadow.bevel(bevel), CssShadow.slab(_depth + 1, slab)])
        : (Offset.zero, [CssShadow.bevel(bevel), CssShadow.slab(_depth, slab)]);
    return (FaceLook(face: face, edge: edge, dashed: dashed, shift: shift, shadows: shadows), ink);
  }
}
