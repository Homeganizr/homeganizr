import 'package:flutter/widgets.dart';

import '../core/l10n/l10n.dart';
import '../design/design.dart';
import 'shell_head.dart';
import 'shell_page.dart';

/// Stands in the place of a screen that is not built yet: its heading in the frame, and one line that says so. Delete it
/// with its last use.
class ComingScreen extends StatelessWidget {
  const ComingScreen({super.key, required this.title, this.inner = false, this.menuOnPhone = true});

  final String Function(AppLocalizations texts) title;

  /// A screen below one of the main ones: a smaller title and no "Add task".
  final bool inner;

  /// See [ShellPage.menuOnPhone].
  final bool menuOnPhone;

  @override
  Widget build(BuildContext context) => ShellPage(
    menuOnPhone: menuOnPhone,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ShellHead(title(context.l10n), look: inner ? HeadingLook.h1 : HeadingLook.mega, showAdd: !inner),
        ArcadeText(context.l10n.comingText, style: context.type.bodyDim),
      ],
    ),
  );
}
