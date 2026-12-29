import 'package:flutter/widgets.dart';

import 'gen/app_localizations.dart';

export 'gen/app_localizations.dart' show AppLocalizations, lookupAppLocalizations;
export 'rich_text.dart';

extension L10nContext on BuildContext {
  /// The texts in the current language: `context.l10n.screensNowTitle`.
  AppLocalizations get l10n => AppLocalizations.of(this);
}
