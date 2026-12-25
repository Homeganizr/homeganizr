import '../../../core/format/days.dart';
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

/// Whether an item belongs on "Expiring soon", by the server's rule for that list: its date is in the next 7 days or
/// has passed.
bool expiresSoon(String? expiresOn, {required String today}) =>
    expiresOn != null && expiresOn.compareTo(addDays(today, 7)) <= 0;

/// Whether an item belongs on "Running low", by the server's rule for that list. One that is not counted is never low.
bool isLow({required int? quantity, required int? minimum}) =>
    quantity != null && minimum != null && quantity < minimum;
