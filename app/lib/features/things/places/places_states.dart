import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/query.dart';
import '../../../design/design.dart';

/// In the place of the places while there are none to show: they are being read, or the read failed.
class PlacesNotRead extends StatelessWidget {
  const PlacesNotRead(this.answer, {super.key});

  final Answer<PlaceTree> answer;

  @override
  Widget build(BuildContext context) => answer.failure == null
      ? LoadingLine(context.l10n.placesLoading, id: 'places')
      : EmptyState(context.l10n.placesLoadFailed, action: _TryAgain(busy: answer.reading));
}

/// Above the places on screen, when a later read failed.
class PlacesNote extends StatelessWidget {
  const PlacesNote(this.answer, {super.key});

  final Answer<PlaceTree> answer;

  @override
  Widget build(BuildContext context) => NoteRegion(
    id: 'places',
    child: answer.data == null || answer.failure == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: ArcadeSpace.s4),
            child: Note(
              context.l10n.placesLoadFailed,
              look: NoteLook.field,
              action: _TryAgain(busy: answer.reading),
            ),
          ),
  );
}

class _TryAgain extends ConsumerWidget {
  const _TryAgain({required this.busy});

  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ArcadeButton(
    id: 'places.retry',
    label: context.l10n.placesRetry,
    size: ButtonSize.sm,
    busy: busy,
    onPressed: () => ref.read(householdPlacesProvider.notifier).tryAgain(),
  );
}
