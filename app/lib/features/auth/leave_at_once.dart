import 'package:flutter/widgets.dart';

/// Stands in for a screen that has nothing to show at its address: it draws nothing, and calls [leave] after the frame.
class LeaveAtOnce extends StatefulWidget {
  const LeaveAtOnce(this.leave, {super.key});

  /// Opens the other address, in the place of this one: "Back" does not return here.
  final void Function(BuildContext context) leave;

  @override
  State<LeaveAtOnce> createState() => _LeaveAtOnceState();
}

class _LeaveAtOnceState extends State<LeaveAtOnce> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.leave(context);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
