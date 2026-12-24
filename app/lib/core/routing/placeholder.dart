import 'package:material_ui/material_ui.dart';

/// Stands in for a screen that is not built yet: a line of text, without any design. Delete it with its last use.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage(this.text, {super.key, this.action, this.onAction, this.other, this.onOther});

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final String? other;
  final VoidCallback? onOther;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        // It scrolls in a low window with a large text.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Text(text, textAlign: TextAlign.center),
              if (action case final action?) _key('session.retry', action, onAction),
              if (other case final other?) _key('session.server', other, onOther),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _key(String id, String label, VoidCallback? onPressed) => MergeSemantics(
    child: Semantics(
      identifier: 'button.$id',
      child: TextButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}
