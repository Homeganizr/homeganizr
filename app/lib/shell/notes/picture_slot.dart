import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import '../../features/things/pictures/pictures.dart';
import '../../features/things/pictures/unsent.dart';

/// Where the app says that a picture that somebody chose or removed did not go through, wherever they have gone since.
class PictureSlot extends ConsumerWidget {
  const PictureSlot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The screen may be scrolled down, past the note.
    ref.listen(unsentProvider, (_, unsent) {
      if (unsent == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.findRenderObject()?.showOnScreen();
      });
    });
    final texts = context.l10n;
    return NoteRegion(
      id: 'picture',
      child: switch (ref.watch(unsentProvider)) {
        final unsent? => Padding(
          padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
          child: Note(
            switch (unsent.what) {
              PictureChange.send => '${texts.pictureUnsent(name: unsent.name)}\n${unsentReason(texts, unsent.refused)}',
              PictureChange.remove => texts.pictureUnremoved(name: unsent.name),
            },
            action: ArcadeButton(
              id: 'picture.dismiss',
              label: texts.pictureDismiss,
              size: ButtonSize.sm,
              onPressed: ref.read(unsentProvider.notifier).dismiss,
            ),
          ),
        ),
        null => null,
      },
    );
  }
}
