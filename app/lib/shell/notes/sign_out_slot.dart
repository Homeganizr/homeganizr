import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../sign_out.dart';

/// Said when signing out did not work. The page does not change, so without a word the person could think that they are
/// signed out.
class SignOutSlot extends ConsumerWidget {
  const SignOutSlot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The key can be far below the note.
    ref.listen(signOutProvider, (_, now) {
      if (now != SignOutState.failed) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.findRenderObject()?.showOnScreen();
      });
    });
    return NoteRegion(
      id: 'sign-out',
      child: ref.watch(signOutProvider) == SignOutState.failed
          ? Padding(
              padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
              child: Note(context.l10n.shellSignOutFailed),
            )
          : null,
    );
  }
}
