import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// A part of a screen under its own heading, as a region of the page for a screen reader and for tests. It draws nothing.
class PageSection extends StatelessWidget {
  const PageSection({super.key, required this.id, required this.label, required this.child});

  /// Its name for tests: `section.<id>`.
  final String id;

  /// The words of its heading.
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    identifier: 'section.$id',
    role: SemanticsRole.region,
    label: label,
    child: child,
  );
}
