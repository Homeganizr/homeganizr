import 'package:flutter/widgets.dart';

import '../core/format/format.dart';
import '../core/l10n/l10n.dart';
import '../design/design.dart';

/// The words of an [ArcadeDateField]. [format] is what `formatProvider` holds.
///
/// A date in digits starts with the day, except for a member who reads English on a device from the United States, or
/// from no named country, as in a browser.
DateWords dateWords(BuildContext context, Format format) {
  final texts = context.l10n;
  final device = View.of(context).platformDispatcher.locale;
  final dayFirst = !(format.language == 'en' && const [null, '', 'US'].contains(device.countryCode));
  return DateWords(
    dayFirst: dayFirst,
    placeholder: dayFirst ? texts.pickerDayFirst : texts.pickerMonthFirst,
    choose: texts.pickerDate,
    previousMonth: texts.pickerPreviousMonth,
    nextMonth: texts.pickerNextMonth,
    today: texts.screensTasksNextToday,
    clear: texts.pickerClear,
    cancel: texts.screensEditorCancelKey,
    weekdays: [for (var i = 0; i < 7; i++) format.weekdayKey(i)],
    monthYear: (day) => format.upperFirst(format.monthYear(day)),
    longDay: format.longDay,
  );
}

/// The words of an [ArcadeTimeField]. [format] is what `formatProvider` holds.
TimeWords timeWords(BuildContext context, Format format) {
  final texts = context.l10n;
  return TimeWords(
    is12Hour: format.is12Hour,
    placeholder: format.is12Hour ? texts.pickerTimeFormat12 : texts.pickerTimeFormat24,
    choose: texts.pickerTime,
    hour: texts.pickerHour,
    minute: texts.pickerMinute,
    set: texts.pickerSet,
    clear: texts.pickerClear,
    cancel: texts.screensEditorCancelKey,
    show: format.time,
  );
}
