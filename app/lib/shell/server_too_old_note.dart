import 'package:flutter/widgets.dart';

import '../core/l10n/l10n.dart';
import '../design/design.dart';

/// Stands in the place of what the server is too old for, and says who can change that. Show it while
/// `serverHasProvider` is false for the feature (core/server/server_feature.dart).
class ServerTooOldNote extends StatelessWidget {
  const ServerTooOldNote(this.what, {super.key});

  /// What is missing. Its name for tests is `note.server-too-old.<what>`.
  final String what;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    identifier: 'note.server-too-old.$what',
    child: Note(context.l10n.serverTooOldNote, look: NoteLook.field),
  );
}
