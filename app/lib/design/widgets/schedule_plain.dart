import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../base/arcade_text.dart';
import '../base/face.dart';
import '../theme.dart';
import '../tokens.dart';
import 'type.dart';

/// One of the next dates of a schedule, in words that the caller has already formatted.
@immutable
class NextDate {
  const NextDate({required this.weekday, required this.date, this.semanticDate, this.today});

  /// "Wed".
  final String weekday;

  /// "2 Dec 2026".
  final String date;

  /// "Wednesday 2 December 2026".
  final String? semanticDate;

  /// "Today", when it is.
  final String? today;
}

/// "In plain words": the sentence of a schedule, its note and its next dates, on a magenta slab. The sentence comes from
/// the server, in the person's language.
class SchedulePlain extends StatelessWidget {
  /// What the server answered.
  const SchedulePlain({
    super.key,
    required this.label,
    required String this.sentence,
    this.note,
    this.datesLabel,
    this.dates = const [],
    this.more,
    this.extra,
  }) : message = null,
       isProblem = false,
       isEcho = false;

  /// While the answer is on its way, or what to fill in first.
  const SchedulePlain.waiting({
    super.key,
    required this.label,
    required String this.message,
    this.isEcho = false,
    this.extra,
  }) : sentence = null,
       note = null,
       datesLabel = null,
       dates = const [],
       more = null,
       isProblem = false;

  /// What is wrong with the schedule, told plainly.
  const SchedulePlain.problem({super.key, required this.label, required String this.message, this.extra})
    : sentence = null,
      note = null,
      datesLabel = null,
      dates = const [],
      more = null,
      isProblem = true,
      isEcho = false;

  /// "In plain words".
  final String label;
  final String? sentence;
  final String? note;

  /// "Next dates". The part with the dates shows when it is given.
  final String? datesLabel;
  final List<NextDate> dates;

  /// A line under the dates: "Then it ends."
  final String? more;
  final String? message;
  final bool isProblem;

  /// The note at a field says the same and is announced there: a screen reader does not hear it here too.
  final bool isEcho;

  /// Facts that the editor adds under a dashed rule.
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = context.type;
    return Padding(
      padding: const EdgeInsets.only(right: ArcadeDepth.lg, bottom: ArcadeDepth.lg),
      child: Face(
        look: FaceLook(
          face: colors.surfaceWell,
          edge: colors.actionFace,
          radius: ArcadeRadius.md,
          shadows: [CssShadow.slab(ArcadeDepth.lg, colors.actionSlab)],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SmallLabel(label, tint: Tint.magenta),
              ),
              Semantics(
                container: true,
                liveRegion: !kIsWeb,
                role: kIsWeb ? SemanticsRole.status : SemanticsRole.none,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (message case final message?)
                      ExcludeSemantics(
                        excluding: isEcho,
                        child: ArcadeText(
                          message,
                          style: isProblem ? type.text(16, height: 1.35, bold: true) : type.bodyDim,
                        ),
                      ),
                    if (sentence case final sentence?)
                      ArcadeText(sentence, style: type.text(context.isComputer ? 22 : 19, height: 1.35, bold: true)),
                    if (note case final note?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ArcadeText(note, style: type.small),
                      ),
                  ],
                ),
              ),
              if (datesLabel case final datesLabel?)
                ..._section([
                  SmallLabel(datesLabel),
                  if (dates.isNotEmpty) const SizedBox(height: 10),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [for (final date in dates) _date(context, date)],
                  ),
                  if (more case final more?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ArcadeText(more, style: type.small),
                    ),
                ]),
              if (extra case final extra?) ..._section([extra]),
            ],
          ),
        ),
      ),
    );
  }

  static List<Widget> _section(List<Widget> children) => [
    const SizedBox(height: 16),
    const DashedRule(),
    const SizedBox(height: 14),
    ...children,
  ];

  Widget _date(BuildContext context, NextDate date) {
    final colors = context.colors;
    final type = context.type;
    final today = date.today != null;
    return Semantics(
      container: true,
      label: [date.semanticDate ?? date.date, ?date.today].join(', '),
      excludeSemantics: true,
      child: Row(
        spacing: 10,
        children: [
          Face(
            look: FaceLook(
              face: today ? colors.stateLit : colors.none,
              edge: today ? colors.stateLit : colors.stateSlab,
              radius: 0,
            ),
            minWidth: 46,
            padding: const EdgeInsets.fromLTRB(3, 4, 3, 3),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              child: ArcadeText(
                date.weekday.toUpperCase(),
                style: type.pixel(11, height: 1, color: today ? colors.textOnLit : colors.stateSoft),
              ),
            ),
          ),
          Expanded(
            child: ArcadeText.rich(
              TextSpan(
                children: [
                  TextSpan(text: date.date),
                  if (date.today case final word?)
                    TextSpan(
                      text: '   · $word',
                      style: TextStyle(fontSize: 14, color: colors.stateSoft),
                    ),
                ],
              ),
              style: type.bodyStrong,
            ),
          ),
        ],
      ),
    );
  }
}
