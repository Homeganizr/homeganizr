import 'dart:ui';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/device.dart';

part 'language.g.dart';

/// The languages of the app. The first one is used when the device asks for none of them.
const supportedLanguages = [Locale('en'), Locale('fr'), Locale('es')];

/// Where the device keeps the choice.
const languageKey = 'homeganizr.language';

/// The language that the app starts in: the [remembered] one, or else the first of the [device]'s list that the app has.
Locale startLanguage(String? remembered, List<Locale> device) =>
    _supported([if (remembered != null) Locale(remembered)]) ?? _supported(device) ?? supportedLanguages.first;

/// The language of every text on screen, and of what the server is asked for.
///
/// It is the choice that the device remembers, or else the first language of the device that the app has. When somebody
/// signs in, the session calls [choose] with the language of their account.
@Riverpod(keepAlive: true)
class CurrentLanguage extends _$CurrentLanguage {
  @override
  Locale build() {
    final storage = ref.watch(deviceStorageProvider);
    // Another tab chose a language. It has stored it already.
    ref.onDispose(
      storage.watch(languageKey, (code) {
        final chosen = _supported([if (code != null) Locale(code)]);
        if (chosen != null && chosen != state) state = chosen;
      }),
    );
    return startLanguage(storage.read(languageKey), PlatformDispatcher.instance.locales);
  }

  /// Changes the language at once and remembers it on this device. A code that the app does not have changes nothing.
  ///
  /// It does not save the choice on the account: `Session.chooseLanguage` does.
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
