import 'dart:ui';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/device.dart';

part 'language.g.dart';

/// The languages of the app. The first one is used when the device asks for none of them.
const supportedLanguages = [Locale('en'), Locale('fr'), Locale('es')];

/// Where the device keeps the choice. The React app uses the same name.
const languageKey = 'homeganizr.language';

/// The language of every text on screen, and of what the server is asked for.
///
/// It is the choice that the device remembers, or else the first language of the device that the app has. When somebody
/// signs in, the session calls [choose] with the language of their account.
@Riverpod(keepAlive: true)
class CurrentLanguage extends _$CurrentLanguage {
  @override
  Locale build() {
    final remembered = ref.watch(deviceStorageProvider).read(languageKey);
    return _supported([if (remembered != null) Locale(remembered)]) ??
        _supported(PlatformDispatcher.instance.locales) ??
        supportedLanguages.first;
  }

  /// Changes the language at once and remembers it on this device. A code that the app does not have changes nothing.
  ///
  /// It does not save the choice on the account. That comes with the House screen.
  void choose(String code) {
    final chosen = _supported([Locale(code)]);
    if (chosen == null) return;
    ref.read(deviceStorageProvider).write(languageKey, chosen.languageCode);
    if (chosen != state) state = chosen;
  }
}

Locale? _supported(List<Locale> wanted) {
  for (final locale in wanted) {
    for (final supported in supportedLanguages) {
      if (supported.languageCode == locale.languageCode) return supported;
    }
  }
  return null;
}
