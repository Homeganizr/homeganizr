import 'package:material_ui/material_ui.dart';

/// Stands in for a screen that is not built yet: a line of text, without any design. Delete it with its last use.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text),
          if (action case final action?) TextButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    ),
  );
}
