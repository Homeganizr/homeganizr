import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../core/server/app_update.dart';
import '../../design/design.dart';

/// "An update of the app is available", on a phone or a tablet whose app is older than the version that the server
/// recommends. The app goes on working.
class UpdateSlot extends ConsumerWidget {
  const UpdateSlot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => NoteRegion(
    id: 'update',
    child: ref.watch(appUpdateProvider) == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
            child: Note(
              context.l10n.appUpdateText,
              action: ArcadeButton(
                id: 'update.dismiss',
                label: context.l10n.appUpdateDismiss,
                size: ButtonSize.sm,
                onPressed: ref.read(appUpdateProvider.notifier).dismiss,
              ),
            ),
          ),
  );
}
