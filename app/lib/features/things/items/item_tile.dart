import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../design/design.dart';
import '../pictures/thumb.dart';

/// The row of an item, in its place and on the two lists: its small picture, its name, what there is to say about it
/// and its count.
class ItemTile extends StatelessWidget {
  const ItemTile({
    super.key,
    required this.id,
    required this.name,
    required this.url,
    this.picture,
    this.strong,
    this.lines = const [],
    this.marked,
    this.count,
  });

  final String id;
  final String name;

  /// Where the name leads.
  final String url;
  final Picture? picture;

  /// The line that the list is about: a date, or a count.
  final String? strong;
  final List<String> lines;

  /// "Highlighted", for the one item that a search or a save led to. A screen reader hears it with the name.
  final String? marked;

  /// The keys of an item that is counted.
  final Widget? count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    final lit = marked != null;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'row.$id',
      child: Face(
        minHeight: 64,
        look: FaceLook(
          face: colors.surfacePage,
          edge: lit ? colors.stateLit : colors.borderLine,
          shadows: [if (lit) CssShadow.glow(colors.stateGlow)],
        ),
        padding: const EdgeInsets.symmetric(horizontal: ArcadeSpace.s3, vertical: 10),
        child: Align(
          heightFactor: 1,
          child: FlexWrap(
            columnGap: ArcadeSpace.s3,
            rowGap: 10,
            children: [
              Thumb(picture: picture),
              FlexItem(
                // On the narrowest phones the count goes under the name rather than squeeze it.
                basis: context.windowWidth < 360 ? 150 : 80,
                grow: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    SizedBox(width: double.infinity, child: _name(context)),
                    if (strong case final strong?) ArcadeText(strong, style: type.text(ArcadeType.fsSmall, bold: true)),
                    for (final line in lines) ArcadeText(line, style: type.small),
                  ],
                ),
              ),
              if (count case final count?) FlexItem(pushToEnd: true, child: count),
            ],
          ),
        ),
      ),
    );
  }

  /// All of the room up to the count opens the item, and has the ring.
  Widget _name(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      onPressed: () => context.go(url),
      keys: PressKeys.link,
      selectable: true,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'link.$id',
        label: name,
        hint: marked,
        link: true,
        linkUrl: Uri.parse(url),
        onTap: onTap,
      ),
      builder: (context, state) => LinkRing(
        focused: state.focused,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ArcadeText(
            name,
            style: context.type.rowName.copyWith(color: state.hovered ? colors.stateLit : null),
            rule: state.hovered ? TextRule(colors.stateLit, fromBaseline: 0.12, width: 1) : null,
          ),
        ),
      ),
    );
  }
}
