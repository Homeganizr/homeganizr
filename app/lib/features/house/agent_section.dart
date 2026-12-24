import 'package:flutter/widgets.dart';

import '../../design/design.dart';
import 'parts/keep_focus.dart';

/// A part about agents inside a panel: a dashed rule, a small yellow heading and what is under it.
class AgentSection extends StatelessWidget {
  const AgentSection({super.key, required this.id, required this.title, required this.place, required this.children});

  /// Its name for tests: `section.<id>`.
  final String id;
  final String title;

  /// Holds the keyboard when the control in this part goes away. Make it with [FocusPlace.placeNode].
  final FocusNode place;

  /// They stand 12px apart. A note that comes and goes brings its own room, so put it last inside one of them.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FocusPlace(
    node: place,
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.$id',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: ArcadeSpace.s4),
          const DashedRule(),
          const SizedBox(height: 18),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ArcadeSpace.s3,
            children: [
              SmallLabel(title, tint: Tint.yellow, headingLevel: 3),
              ...children,
            ],
          ),
        ],
      ),
    ),
  );
}

/// Keys, and words beside them, that go on to the next line when there is no room.
class AgentKeys extends StatelessWidget {
  const AgentKeys({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: ArcadeSpace.s3,
      runSpacing: ArcadeSpace.s3,
      children: children,
    ),
  );
}

/// The groups of tools, one below the other.
class AgentToolGroups extends StatelessWidget {
  const AgentToolGroups({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: ArcadeSpace.s4,
    children: children,
  );
}

/// The tools of one group under its name. The name is a heading over plain words, and the name of the group for a screen
/// reader over switches.
class AgentToolGroupBox extends StatelessWidget {
  const AgentToolGroupBox({super.key, required this.name, required this.heading, required this.children});

  final String name;
  final bool heading;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: heading ? null : name,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A heading over plain words has more room around it than a name over switches.
        Padding(
          padding: heading
              ? const EdgeInsets.only(top: ArcadeSpace.s4, bottom: ArcadeSpace.s4 + ArcadeSpace.s1)
              : const EdgeInsets.only(top: ArcadeSpace.s1, bottom: ArcadeSpace.s3),
          child: ExcludeSemantics(
            excluding: !heading,
            child: SmallLabel(name, tint: Tint.yellow, headingLevel: heading ? 4 : null),
          ),
        ),
        RowList(gap: ArcadeSpace.s1, children: children),
      ],
    ),
  );
}
