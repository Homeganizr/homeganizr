import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format/days.dart';
import '../../core/format/format.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';

/// The weeks that Upcoming covers, Monday to Sunday, from the week of today to the week of the last day. Only for the
/// computer.
///
/// A day with something planned is a raised key that leads to its date. Today is lit and opens Now. Any other day of the
/// window is a text that says that nothing is planned. A day outside it is dim and silent. The first day of a month
/// carries its month, so the weeks need no month title.
class UpcomingCalendar extends ConsumerWidget {
  const UpcomingCalendar({
    super.key,
    required this.today,
    required this.to,
    required this.planned,
    required this.onJump,
    required this.todayUrl,
  });

  /// The household's day, and the last day of the window.
  final String today;
  final String to;

  /// The dates that have something planned.
  final Set<String> planned;

  /// Moves the list, and the focus, to that date.
  final ValueChanged<String> onJump;

  /// Where the key of today leads: Now, with the filter of the screen.
  final String todayUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final colors = context.colors;
    final format = ref.watch(formatProvider);
    final first = mondayOf(today);
    final weeks = daysBetween(first, to) ~/ 7 + 1;

    Widget week(List<Widget> cells) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [for (final cell in cells) Expanded(child: cell)],
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      identifier: 'section.calendar',
      role: SemanticsRole.navigation,
      label: texts.screensUpcomingCalendarTitle,
      child: Face(
        look: FaceLook(face: colors.surfaceCard, edge: colors.borderLine, radius: ArcadeRadius.md),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FlexWrap(
              columnGap: 10,
              rowGap: 4,
              children: [
                Heading(texts.screensUpcomingCalendarTitle, look: HeadingLook.h3, level: 2, id: 'calendar'),
                FlexItem(
                  pushToEnd: true,
                  child: SmallLabel(
                    texts.screensUpcomingCalendarRange(
                      from: format.dayMonthShort(first),
                      to: format.dayMonthShort(addDays(first, weeks * 7 - 1)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
              child: Column(
                spacing: 6,
                children: [
                  ExcludeSemantics(
                    child: week([
                      for (var day = 0; day < 7; day++)
                        SmallLabel(format.weekdayKey(day), textAlign: TextAlign.center, style: context.type.pixel(11)),
                    ]),
                  ),
                  for (var at = 0; at < weeks; at++)
                    week([for (var day = 0; day < 7; day++) _day(context, format, addDays(first, at * 7 + day))]),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ArcadeText(texts.screensUpcomingCalendarNote, style: context.type.small),
          ],
        ),
      ),
    );
  }

  Widget _day(BuildContext context, Format format, String day) {
    final texts = context.l10n;
    final colors = context.colors;
    const down = Offset(ArcadeDepth.sm, ArcadeDepth.sm);

    Widget cell(Color ink, {FaceLook? look, bool ringed = false, bool underlined = false}) => Face(
      look: look ?? FaceLook(face: colors.none, edge: colors.none),
      ringed: ringed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36, minWidth: double.infinity),
        child: Stack(
          alignment: Alignment.center,
          children: [
            ArcadeText(
              '${dayOfMonth(day)}',
              style: context.type.text(ArcadeType.fsSmall, height: 1, bold: true, color: ink),
              rule: underlined ? TextRule(ink, fromBaseline: 3 / 14, width: 1) : null,
            ),
            if (dayOfMonth(day) == 1)
              Positioned(
                top: 2,
                left: 0,
                right: 0,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ArcadeText(
                    format.monthShort(day).toUpperCase(),
                    style: context.type.pixel(9, height: 1, color: colors.labelAccent),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (day.compareTo(today) < 0 || day.compareTo(to) > 0) return ExcludeSemantics(child: cell(colors.textOff));
    if (day == today) {
      return Pressable(
        onPressed: () => context.go(todayUrl),
        keys: PressKeys.link,
        semantics: (onTap) => SemanticsProperties(
          identifier: 'link.calendar.today',
          label: texts.screensUpcomingCalendarToday(date: format.weekdayDayMonth(day, today: today)),
          link: true,
          linkUrl: Uri.parse(todayUrl),
          onTap: onTap,
        ),
        builder: (context, state) => cell(
          colors.stateLit,
          ringed: state.focused,
          underlined: state.hovered,
          look: FaceLook(
            face: colors.surfaceWell,
            edge: colors.stateLit,
            shift: down,
            shadows: [CssShadow.glow(colors.stateGlow)],
          ),
        ),
      );
    }
    if (planned.contains(day)) {
      return Pressable(
        onPressed: () => onJump(day),
        semantics: (onTap) => SemanticsProperties(
          identifier: 'button.calendar.$day',
          label: format.longDay(day),
          button: true,
          onTap: onTap,
        ),
        builder: (context, state) => cell(
          colors.textStrong,
          ringed: state.focused,
          look: FaceLook(
            face: colors.surfaceKey,
            edge: colors.borderKey,
            shift: state.pressed
                ? down
                : state.hovered
                ? const Offset(-1, -1)
                : Offset.zero,
            shadows: [
              CssShadow.slab(
                state.pressed
                    ? 0
                    : state.hovered
                    ? ArcadeDepth.sm + 1
                    : ArcadeDepth.sm,
                colors.keySlab,
              ),
            ],
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      label: texts.screensUpcomingCalendarNothing(date: format.longDay(day)),
      excludeSemantics: true,
      child: cell(colors.textFaint),
    );
  }
}
