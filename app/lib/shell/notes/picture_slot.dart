import 'package:flutter/widgets.dart';

import '../../design/design.dart';

/// Where the app says that a picture that somebody chose or removed did not go through, wherever they have gone since.
/// The app does not send pictures yet, so it stays empty.
class PictureSlot extends StatelessWidget {
  const PictureSlot({super.key});

  @override
  Widget build(BuildContext context) => const NoteRegion(id: 'picture');
}
