import 'package:flutter/widgets.dart';

import '../../../design/design.dart';

// STAND-IN for the shared date field: a plain field that shows the day as the server writes it.
class DateFieldStandIn extends StatelessWidget {
  const DateFieldStandIn({super.key, required this.id, required this.label, this.value});

  final String id;
  final String label;

  /// `2026-12-05`.
  final String? value;

  @override
  Widget build(BuildContext context) =>
      ArcadeTextInput(id: id, label: label, initialValue: value, keyboardType: TextInputType.datetime);
}
