import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../core/l10n/l10n.dart';
import '../design/design.dart';
import 'places.dart';
import 'route_change.dart';

/// A screen's own key in the place of "Add task": where it leads and what it says.
@immutable
class ShellAction {
  const ShellAction({required this.id, required this.label, required this.url});

  /// Its name for tests: `link.<id>`.
  final String id;
  final String label;
  final String url;
}

/// The top of a screen: its title, and on the computer its main key, which is "Add task" unless the screen says
/// otherwise. The phone shows "Add task" only on the screens that ask for it with [addOnPhone].
class ShellHead extends StatelessWidget {
  const ShellHead(
    this.title, {
    super.key,
    this.eyebrow,
    this.sub,
    this.subLine,
    this.look = HeadingLook.mega,
    this.showAdd = true,
    this.addOnPhone = false,
    this.action,
  });

  final String title;
  final String? eyebrow;
  final String? sub;

  /// In the place of [sub]: a line with a link in it.
  final Widget? subLine;

  /// Mega for the main screens, h1 for the editor and the other inner screens.
  final HeadingLook look;

  /// Whether the key is there at all.
  final bool showAdd;

  /// The screens of tasks have "Add task" on the phone too.
  final bool addOnPhone;
  final ShellAction? action;

  @override
  Widget build(BuildContext context) => PageHead(
    title,
    eyebrow: eyebrow,
    sub: sub,
    subLine: subLine,
    look: look,
    actionOnPhone: addOnPhone && showAdd && action == null,
    aroundTitle: (heading) => ScreenHeading(title: title, child: heading),
    action: switch (action) {
      final action? => ArcadeButton.link(
        id: action.id,
        label: action.label,
        plus: true,
        variant: ButtonVariant.primary,
        size: ButtonSize.lg,
        url: action.url,
        onPressed: () => context.go(action.url),
      ),
      null when showAdd => ArcadeButton.link(
        id: 'add-task',
        label: context.l10n.shellAddTask,
        plus: true,
        variant: ButtonVariant.primary,
        size: ButtonSize.lg,
        url: newTaskPath,
        onPressed: () => goToNewTask(context),
      ),
      null => null,
    },
  );
}
