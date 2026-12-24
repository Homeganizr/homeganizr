import 'package:flutter/widgets.dart';

import '../../../design/design.dart';

/// The two halves of Things and of the page of a place: under each other on a phone, side by side on a computer.
class PlaceBoard extends StatelessWidget {
  const PlaceBoard({super.key, required this.main, required this.beside});

  final Widget main;
  final Widget beside;

  @override
  Widget build(BuildContext context) {
    if (!context.isComputer) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ArcadeSpace.s6,
        children: [_limited(main), _limited(beside)],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 44,
      children: [
        Expanded(flex: 135, child: _limited(main)),
        Expanded(flex: 100, child: beside),
      ],
    );
  }

  Widget _limited(Widget part) => Align(
    alignment: Alignment.topLeft,
    heightFactor: 1,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: part),
  );
}
