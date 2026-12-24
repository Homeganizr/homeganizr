import 'package:flutter/widgets.dart';

import '../base/flex_wrap.dart';
import '../theme.dart';
import '../tokens.dart';

/// The keys at the end of a form: [main] saves it, [others] leave it. Below 1000px they stand side by side, and [main]
/// takes the room that is left. On a computer they stand under each other, as wide as their place.
class FormKeys extends StatelessWidget {
  const FormKeys({super.key, required this.main, this.others = const []});

  final Widget main;
  final List<Widget> others;

  @override
  Widget build(BuildContext context) => context.isComputer
      ? Padding(
          padding: const EdgeInsets.only(right: ArcadeDepth.md, bottom: ArcadeDepth.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [main, ...others],
          ),
        )
      : FlexWrap(
          columnGap: 12,
          rowGap: 12,
          children: [
            FlexItem(grow: true, child: main),
            for (final other in others) FlexItem(child: other),
          ],
        );
}
