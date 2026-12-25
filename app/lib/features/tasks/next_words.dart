import '../../core/api/gen/homeganizr_api.dart';
import '../../core/format/days.dart';
import '../../core/format/format.dart';
import '../../core/l10n/gen/app_localizations.dart';

/// When a task is next, in the words of All tasks, and whether it is on Now already. Never since when. Null for a word
/// of a newer server.
(String, bool)? nextWords(
  TaskNext? next,
  String? date, {
  required String today,
  required AppLocalizations texts,
  required Format format,
}) => switch (next) {
  TaskNext.nextToday => (texts.screensTasksNextToday, true),
  TaskNext.nextOnListNow => (texts.screensTasksNextListNow, true),
  TaskNext.nextDate when date == addDays(today, 1) => (texts.screensTasksNextTomorrow, false),
  TaskNext.nextDate when date != null => (format.shortDay(date, today: today), false),
  TaskNext.nextDeadline when date != null => (
    texts.screensTasksNextBy(date: format.shortDay(date, today: today)),
    false,
  ),
  TaskNextKnown() => (texts.screensTasksNextAnyTime, false),
  TaskNextUnknown() || null => null,
};
