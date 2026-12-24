import 'package:flutter/widgets.dart';

import '../../design/design.dart';

/// Where "A new version is ready" goes, as a `NewVersionNote`. The live connection does not keep the server's version
/// yet, so it stays empty.
class NewVersionSlot extends StatelessWidget {
  const NewVersionSlot({super.key});

  @override
  Widget build(BuildContext context) => const NoteRegion(id: 'new-version');
}
