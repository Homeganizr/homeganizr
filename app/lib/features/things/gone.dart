import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../design/design.dart';
import '../../shell/shell.dart';

/// In the place of a place or an item that is deleted, unknown or of another household. The three look the same. When it
/// goes while the member is on it, nothing on the page holds the focus any more, so the way back takes it.
class Gone extends StatefulWidget {
  const Gone({super.key, required this.id, required this.title, required this.action});

  /// The name of the way back for tests: `link.<id>`.
  final String id;

  /// What is not there.
  final String title;

  /// The words of the way back to Things.
  final String action;

  @override
  State<Gone> createState() => _GoneState();
}

class _GoneState extends State<Gone> {
  static const _things = '/things';
  final _back = FocusNode(debugLabel: 'back to Things');

  @override
  void initState() {
    super.initState();
    // Not from a control of the menu that somebody is using.
    moveKeyboard(_back, scope: _back);
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: ArcadeSpace.s4,
    children: [
      ScreenHeading(
        title: widget.title,
        child: Heading(widget.title, look: HeadingLook.h1, id: 'page'),
      ),
      ArcadeButton.link(
        id: widget.id,
        label: widget.action,
        url: _things,
        variant: ButtonVariant.primary,
        size: ButtonSize.sm,
        focusNode: _back,
        onPressed: () => context.go(_things),
      ),
    ],
  );
}
