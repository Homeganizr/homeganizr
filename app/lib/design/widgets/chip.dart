import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../theme.dart';
import '../tokens.dart';

/// The colour that marks a person. Cyan is never one: it means state.
enum MemberColor {
  magenta,
  yellow,
  lime,
  violet,
  sky;

  Color of(ArcadeColors colors) => switch (this) {
    MemberColor.magenta => colors.memberMagenta,
    MemberColor.yellow => colors.memberYellow,
    MemberColor.lime => colors.memberLime,
    MemberColor.violet => colors.memberViolet,
    MemberColor.sky => colors.memberSky,
  };
}

/// The first letter of a name, in capitals.
String initialOf(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty ? '' : trimmed.characters.first.toUpperCase();
}

/// Flat information, never a control. A person carries a coloured block with an initial, a place a cyan outline.
class ArcadeChip extends StatelessWidget {
  const ArcadeChip.person(this.name, {super.key, MemberColor this.color = MemberColor.magenta})
    : _none = false,
      _count = false,
      _said = null;

  const ArcadeChip.place(this.name, {super.key}) : color = null, _none = false, _count = false, _said = null;

  /// "+3", for places that a line does not name. A screen reader says their [names].
  const ArcadeChip.more(int count, {super.key, required String names})
    : name = '+$count',
      color = null,
      _none = false,
      _count = false,
      _said = names;

  /// "2/5": how far something is. It is quieter than the others. A screen reader says [said].
  const ArcadeChip.count(this.name, {super.key, required String this._said})
    : color = null,
      _none = false,
      _count = true;

  /// "Nobody" or "No place", in the words that the caller gives.
  const ArcadeChip.none(this.name, {super.key}) : color = null, _none = true, _count = false, _said = null;

  final String name;
  final MemberColor? color;
  final bool _none;
  final bool _count;

  /// What a screen reader says in place of [name].
  final String? _said;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final isPlace = color == null && !_none && !_count;
    return Face(
      minHeight: 26,
      look: FaceLook(
        face: colors.surfacePage,
        edge: isPlace
            ? colors.stateSlab
            : _count
            ? colors.borderLine
            : colors.borderKey,
        dashed: _none,
      ),
      padding: EdgeInsets.only(left: color == null ? 8 : 3, right: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (color case final color?)
            ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                color: color.of(colors),
                child: Align(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: ArcadeText(initialOf(name), style: type.display(11, color: colors.textOnLit)),
                ),
              ),
            ),
          if (isPlace && _said == null)
            DecoratedBox(
              decoration: BoxDecoration(border: Border.all(color: colors.stateLit, width: 2)),
              child: const SizedBox.square(dimension: 8),
            ),
          Flexible(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: _none ? 0 : 3),
              child: ArcadeText(
                name,
                semanticsLabel: _said,
                style: type.text(
                  13,
                  height: 1,
                  bold: !_none,
                  color: _none || _count
                      ? colors.textDim
                      : isPlace
                      ? colors.stateSoft
                      : colors.textStrong,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
