import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/language.dart';
import '../../core/session/session.dart';
import '../../design/design.dart';
import 'time_format_save.dart';

/// "Time format": 12-hour or 24-hour, each with an example. The one in effect is lit, chosen or not.
class TimeFormatPanel extends ConsumerWidget {
  const TimeFormatPanel({super.key, required this.number});

  final int number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final member = ref.watch(meProvider)?.member;
    final save = ref.watch(timeFormatSaveProvider);
    final language = ref.watch(currentLanguageProvider).languageCode;
    SegmentedOption option(TimeFormat format, String label) =>
        SegmentedOption(format.toJson(), label, example: Format(language, timeFormat: format).time('20:00'));
    return Panel(
      id: 'time-format',
      number: number,
      title: texts.timeFormatTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ArcadeText(texts.timeFormatNote, style: context.type.bodyDim),
          const SizedBox(height: ArcadeSpace.s4),
          SegmentedControl(
            id: 'time-format',
            legend: texts.timeFormatTitle,
            hideLegend: true,
            value: member?.timeFormat.toJson(),
            // Pressing the lit key makes it the member's own choice, so that a change of language does not move it.
            reselect: member?.chosenTimeFormat == null,
            options: [option(TimeFormat.h12, texts.timeFormatH12), option(TimeFormat.h24, texts.timeFormatH24)],
            busy: save.busy,
            onChanged: (value) =>
                unawaited(ref.read(timeFormatSaveProvider.notifier).choose(TimeFormat.fromJson(value))),
          ),
          NoteRegion(
            id: 'time-format',
            child: save.failed ? ArcadeText(save.words ?? texts.timeFormatFailed, style: context.type.bodyDim) : null,
          ),
        ],
      ),
    );
  }
}
