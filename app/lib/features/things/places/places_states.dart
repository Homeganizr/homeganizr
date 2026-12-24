import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/household/places.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/query/query.dart';
import '../../../shell/shell.dart';

/// [NotRead] for the places.
class PlacesNotRead extends ConsumerWidget {
  const PlacesNotRead(this.answer, {super.key});

  final Answer<PlaceTree> answer;

  @override
  Widget build(BuildContext context, WidgetRef ref) => NotRead(
    id: 'places',
    answer: answer,
    loading: context.l10n.placesLoading,
    failed: context.l10n.placesLoadFailed,
    tryAgain: () => ref.read(householdPlacesProvider.notifier).tryAgain(),
  );
}

/// [ReadFailedNote] for the places.
class PlacesNote extends ConsumerWidget {
  const PlacesNote(this.answer, {super.key});

  final Answer<PlaceTree> answer;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ReadFailedNote(
    id: 'places',
    answer: answer,
    failed: context.l10n.placesLoadFailed,
    tryAgain: () => ref.read(householdPlacesProvider.notifier).tryAgain(),
  );
}
