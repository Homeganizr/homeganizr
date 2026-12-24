import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device/window.dart';
import '../../core/l10n/l10n.dart';
import '../../core/live/new_version.dart';
import '../../design/design.dart';

/// "A new version is ready", when this build and the server are different releases. A device that cannot load the app
/// again says nothing.
class NewVersionSlot extends ConsumerWidget {
  const NewVersionSlot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(browserPageProvider);
    return NoteRegion(
      id: 'new-version',
      child: ref.watch(newVersionProvider) && page.canReload
          ? Padding(
              padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
              child: NewVersionNote(
                text: context.l10n.newVersionText,
                refreshLabel: context.l10n.newVersionRefresh,
                onRefresh: page.reload,
              ),
            )
          : null,
    );
  }
}
