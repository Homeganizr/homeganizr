import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../theme.dart';

/// What a screen shows while it reads: one plain, dim line. Nothing turns or blinks.
class LoadingLine extends StatelessWidget {
  const LoadingLine(this.text, {super.key, required this.id});

  /// "Reading your tasks…"
  final String text;

  /// Its name for tests: `loading.<id>`.
  final String id;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    identifier: 'loading.$id',
    role: SemanticsRole.status,
    child: ArcadeText(text, style: context.type.bodyDim),
  );
}
