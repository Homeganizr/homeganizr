import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/format/format.dart';
import '../../../core/household/member_color.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';

/// "Done before": the last completions that the server gives, each with its day and who did it.
class DoneBefore extends ConsumerWidget {
  const DoneBefore({super.key, required this.completions, required this.members});

  final List<TaskCompletion> completions;
  final List<ListedMember> members;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final format = ref.watch(formatProvider);
    final colors = context.colors;
    if (completions.isEmpty) return ArcadeText(context.l10n.screensEditorHistoryEmpty, style: context.type.bodyDim);
    return RowList(
      gap: 8,
      children: [
        for (final TaskCompletion(:date, :memberId) in completions)
          Face(
            look: FaceLook(face: colors.surfacePage, edge: colors.borderLine),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 6,
                children: [
                  ArcadeText(
                    format.shortDayWithYear(date),
                    semanticsLabel: format.longDay(date),
                    style: context.type.bodyStrong,
                  ),
                  switch (members.where((member) => member.id == memberId).firstOrNull) {
                    final member? => ArcadeChip.person(member.name, color: member.colour.mark),
                    null => ArcadeText(context.l10n.screensEditorFormerMember, style: context.type.bodyDim),
                  },
                ],
              ),
            ),
          ),
      ],
    );
  }
}
