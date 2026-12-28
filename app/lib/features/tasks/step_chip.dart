import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';

/// How far the steps of a task are on its row: "2/5". Nothing for a task without steps.
List<ArcadeChip> stepChip(AppLocalizations texts, List<TaskStep> steps) {
  if (steps.isEmpty) return const [];
  final ticked = steps.where((step) => step.ticked).length;
  return [
    ArcadeChip.count(
      '$ticked/${steps.length}',
      said: texts.chipSteps(ticked: '$ticked', total: '${steps.length}'),
    ),
  ];
}
