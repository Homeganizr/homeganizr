import '../../../core/format/format.dart';
import '../../../core/l10n/gen/app_localizations.dart';

/// "Expired Mon 3 May", "Expires today, …" or "Expires …", against the household's day. Plain words, never an alarm.
String expiryText(AppLocalizations texts, Format format, String expiresOn, {required String today}) {
  final date = format.shortDay(expiresOn, today: today);
  // Days as the server writes them sort as text.
  return switch (expiresOn.compareTo(today)) {
    < 0 => texts.itemsExpired(date: date),
    0 => texts.itemsExpiresToday(date: date),
    _ => texts.itemsExpires(date: date),
  };
}
