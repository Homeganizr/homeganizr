import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import '../../design/design.dart';

/// Stands in the place of a screen while the app asks who is signed in, and, with an [action], when it could not find
/// out.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage(this.text, {super.key, this.action, this.onAction, this.other, this.onOther});

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final String? other;
  final VoidCallback? onOther;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: PageScroll(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: ArcadeSpace.s7) + MediaQuery.paddingOf(context),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 480,
            child: action == null
                ? LoadingLine(text, id: 'session')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: ArcadeSpace.s4,
                    children: [
                      ArcadeText(text, style: context.type.bodyDim),
                      ArcadeButton(
                        id: 'session.retry',
                        label: action!,
                        variant: ButtonVariant.primary,
                        onPressed: onAction,
                      ),
                      if (other case final other?) ArcadeButton(id: 'session.server', label: other, onPressed: onOther),
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}
