import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/bleed.dart';
import '../base/face.dart';
import '../base/flex_wrap.dart';
import '../base/pressable.dart';
import '../icons.dart';
import '../theme.dart';
import '../tokens.dart';
import 'chip.dart';
import 'task_card.dart' show LinkRing;
import 'type.dart';

/// One row of a list that is not a task: a member, a device, a place, an item. What it is, then its keys. The keys go
/// under the name when there is no room beside it.
class ArcadeRow extends StatelessWidget {
  const ArcadeRow({
    super.key,
    required this.id,
    required this.name,
    this.url,
    this.onOpen,
    this.nameMaxLines,
    this.leading,
    this.tags = const [],
    this.lines = const [],
    this.keys = const [],
    this.dashed = false,
    this.lit = false,
    this.dense = false,
    this.edge,
  });

  /// Its name for tests: `row.<id>`, and `link.<id>` for a name that is a link.
  final String id;
  final String name;

  /// Where the name leads.
  final String? url;
  final VoidCallback? onOpen;

  /// Cuts a [name] that is no link, with an ellipsis: for a name that somebody outside the household chose.
  final int? nameMaxLines;

  /// A mark, a picture or a handle.
  final Widget? leading;
  final List<Tag> tags;

  /// Small lines under the name.
  final List<String> lines;
  final List<Widget> keys;

  /// It waits for something (an invite).
  final bool dashed;

  /// The one that is looked for.
  final bool lit;

  /// The rows of the tree of places: 56px high, with less room around.
  final bool dense;

  /// Another colour for its edge: Home at the top of the tree, a row that is dragged.
  final Color? edge;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    Widget link = onOpen == null
        ? ArcadeText(name, style: type.rowName, maxLines: nameMaxLines)
        : Pressable(
            onPressed: onOpen,
            keys: PressKeys.link,
            selectable: true,
            semantics: (onTap) => SemanticsProperties(
              identifier: 'link.$id',
              label: name,
              link: true,
              linkUrl: url == null ? null : Uri.parse(url!),
              onTap: onTap,
            ),
            builder: (context, state) => LinkRing(
              focused: state.focused,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: dense ? 8 : 4),
                child: ArcadeText(
                  name,
                  style: type.rowName.copyWith(color: state.hovered ? colors.stateLit : null),
                  rule: state.hovered ? TextRule(colors.stateLit, fromBaseline: 0.12, width: 1) : null,
                ),
              ),
            ),
          );
    if (onOpen != null) {
      link = dense
          // All of the room up to the keys opens the place, and has the ring.
          ? SizedBox(width: double.infinity, child: link)
          // The room above and below is for the finger and the ring only: the lines keep their place.
          : Bleed(by: const EdgeInsets.symmetric(vertical: 4), child: link);
    }
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'row.$id',
      child: Face(
        minHeight: dense ? 56 : 64,
        look: FaceLook(
          face: colors.surfacePage,
          edge: edge ?? (lit ? colors.stateLit : colors.borderLine),
          dashed: dashed,
          shadows: [if (lit) CssShadow.glow(colors.stateGlow)],
        ),
        padding: dense
            ? const EdgeInsets.fromLTRB(8, 6, 10, 6)
            : const EdgeInsets.symmetric(horizontal: ArcadeSpace.s3, vertical: 10),
        child: Align(
          heightFactor: 1,
          child: FlexWrap(
            columnGap: dense ? ArcadeSpace.s2 : ArcadeSpace.s3,
            rowGap: 10,
            children: [
              // Beside the taller block of an invite, the mark stays with the name.
              if (leading case final leading?) dashed ? FlexItem(atTop: true, child: leading) : leading,
              FlexItem(
                basis: 80,
                grow: true,
                // One group, read whole before the keys: beside a key, its lines would be read by where they begin.
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: ArcadeSpace.s2,
                        runSpacing: ArcadeSpace.s1,
                        children: [link, ...tags],
                      ),
                      for (final line in lines) ArcadeText(line, style: type.small),
                    ],
                  ),
                ),
              ),
              if (keys.isNotEmpty)
                FlexItem(
                  pushToEnd: true,
                  child: Padding(
                    padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
                    child: FlexWrap(columnGap: 10, rowGap: 10, children: keys),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A list of rows, one under the other. A screen reader hears that it is a list and how many rows it has.
class RowList extends StatelessWidget {
  const RowList({super.key, this.gap = 10, required this.children});

  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    role: SemanticsRole.list,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: [
        for (final child in children)
          Semantics(
            key: child.key == null ? null : ValueKey((RowList, child.key)),
            container: true,
            explicitChildNodes: true,
            role: SemanticsRole.listItem,
            child: child,
          ),
      ],
    ),
  );
}

/// A person's marker with their initial. Someone who has not joined yet has no colour: a dashed outline.
class MemberMark extends StatelessWidget {
  const MemberMark(this.name, {super.key, this.color, this.size = 40});

  final String name;
  final MemberColor? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ExcludeSemantics(
      child: Face(
        look: FaceLook(
          face: color?.of(colors) ?? colors.none,
          edge: color == null ? colors.borderKey : colors.none,
          dashed: true,
          radius: 0,
        ),
        child: SizedBox.square(
          dimension: size - 4,
          child: Center(
            // The square has a fixed size, and the name stands beside it.
            child: MediaQuery.withNoTextScaling(
              child: ArcadeText(
                initialOf(name),
                style: context.type.display(
                  (size * 0.45).ceilToDouble(),
                  color: color == null ? colors.textDim : colors.textOnLit,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum TagTint { state, role, dim, accent }

/// A small outlined word beside a name: "Owner" is a role, "Invited" a state, "You" is dim, "Paused" has the accent.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.tint = TagTint.state});

  final String text;
  final TagTint tint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = switch (tint) {
      TagTint.state => colors.stateLit,
      TagTint.role => colors.tagRole,
      TagTint.dim => colors.textDim,
      TagTint.accent => colors.labelAccent,
    };
    return Face(
      look: FaceLook(face: colors.none, edge: color),
      minHeight: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: SmallLabel(text, style: context.type.pixel(11, height: 1, color: color)),
      ),
    );
  }
}

/// The small key with a grip on it, at the start of a row that can be moved. The arrow keys move the row.
class HandleKey extends StatelessWidget {
  const HandleKey({
    super.key,
    required this.id,
    required this.label,
    required this.onMove,
    this.onMoveToEnd,
    this.hint,
    this.held = false,
  });

  /// Its name for tests: `handle.<id>`.
  final String id;

  /// "Move Garage".
  final String label;

  /// -1: one up. 1: one down.
  final ValueChanged<int> onMove;

  /// The Home key (-1) and the End key (1): to the first or the last position.
  final ValueChanged<int>? onMoveToEnd;

  /// How to use it, for a screen reader.
  final String? hint;

  /// A pointer drags it: it stays down, wherever the pointer is.
  final bool held;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      onPressed: () {},
      cursor: held ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
      onKey: (event) {
        final (move, step) = switch (event.logicalKey) {
          LogicalKeyboardKey.arrowUp => (onMove, -1),
          LogicalKeyboardKey.arrowDown => (onMove, 1),
          LogicalKeyboardKey.home => (onMoveToEnd, -1),
          LogicalKeyboardKey.end => (onMoveToEnd, 1),
          _ => (null, 0),
        };
        if (move == null) return KeyEventResult.ignored;
        if (event is! KeyUpEvent) move(step);
        return KeyEventResult.handled;
      },
      semantics: (onTap) => SemanticsProperties(
        identifier: 'handle.$id',
        label: label,
        hint: hint,
        button: true,
        enabled: true,
        onTap: onTap,
      ),
      builder: (context, state) => Face(
        look: FaceLook(
          face: colors.surfaceKey,
          edge: colors.borderKey,
          shift: held || state.pressed
              ? const Offset(ArcadeDepth.sm, ArcadeDepth.sm)
              : state.hovered
              ? const Offset(-1, -1)
              : Offset.zero,
          shadows: held || state.pressed
              ? const []
              : [
                  CssShadow.bevel(colors.keyBevel),
                  CssShadow.slab(state.hovered ? ArcadeDepth.sm + 1 : ArcadeDepth.sm, colors.keySlab),
                ],
        ),
        ringed: state.focused,
        child: SizedBox.square(
          dimension: 36,
          child: Center(child: ArcadeIcon(ArcadeIcons.grip, size: 16, color: colors.stateLit)),
        ),
      ),
    );
  }
}
