import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';

/// The way to a place, as links: Things, then each place that holds it, from Home down.
class PlacePathLinks extends StatelessWidget {
  const PlacePathLinks({super.key, required this.path});

  /// The places above the one that is open, Home first.
  final List<Place> path;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    identifier: 'section.path',
    role: SemanticsRole.navigation,
    label: context.l10n.placesPathLabel,
    child: Padding(
      padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: ArcadeSpace.s2,
        runSpacing: 2,
        children: [
          _Step(id: 'things', label: context.l10n.screensThingsTitle, url: '/things'),
          for (final place in path)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: ArcadeSpace.s2,
              children: [
                ExcludeSemantics(child: ArcadeText('›', style: context.type.small)),
                Flexible(
                  child: _Step(id: place.id, label: place.name, url: '/things/${place.id}'),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step({required this.id, required this.label, required this.url});

  final String id;
  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final lit = context.colors.stateLit;
    return Pressable(
      onPressed: () => context.go(url),
      keys: PressKeys.link,
      selectable: true,
      semantics: (onTap) => SemanticsProperties(
        identifier: 'link.path.$id',
        label: label,
        link: true,
        linkUrl: Uri.parse(url),
        onTap: onTap,
      ),
      builder: (context, state) => LinkRing(
        focused: state.focused,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: ArcadeText(
            label,
            style: context.type.text(ArcadeType.fsSmall, bold: true, color: lit),
            rule: TextRule(lit, fromBaseline: 0.12, width: 1),
          ),
        ),
      ),
    );
  }
}

/// A path in one line: "Home › Garage › Left cupboard".
class PlacePathText extends StatelessWidget {
  const PlacePathText(this.names, {super.key});

  /// From Home down.
  final Iterable<String> names;

  @override
  Widget build(BuildContext context) => ArcadeText(names.join(' › '), style: context.type.small);
}
