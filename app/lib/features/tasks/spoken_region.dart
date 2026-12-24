import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Says [said] to a screen reader and shows nothing. Put it around the page of the screen: outside the part that
/// scrolls it is always there, so that a screen reader is already listening when the words come.
///
/// It stands in for the app's shared announcer until that one exists.
class SpokenRegion extends StatelessWidget {
  const SpokenRegion({super.key, required this.said, required this.child});

  final String said;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      Positioned(
        left: 0,
        top: 0,
        // A region without a size does not exist for a screen reader.
        width: 1,
        height: 1,
        child: IgnorePointer(
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            identifier: 'note.said',
            role: SemanticsRole.status,
            child: said.isEmpty
                ? null
                : Semantics(container: true, liveRegion: !kIsWeb, label: said, child: const SizedBox.expand()),
          ),
        ),
      ),
    ],
  );
}
