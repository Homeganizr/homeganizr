import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/device.dart';
import 'package:homeganizr/core/l10n/language.dart';

const _en = Locale('en');
const _fr = Locale('fr');
const _es = Locale('es');
const _de = Locale('de');

/// What `DeviceStorage` does in a browser that refuses its storage: nothing is read, and nothing is kept.
class _Refused extends DeviceStorage {
  const _Refused();
  @override
  String? read(String key) => null;
  @override
  void write(String key, String value) {}
  @override
  void remove(String key) {}
}

void main() {
  group('a first visit takes the first language of the device that the app has', () {
    for (final (name, device, expected) in [
      ('a region does not matter', [const Locale('fr', 'CA')], _fr),
      ('a script does not matter', [const Locale.fromSubtags(languageCode: 'es', scriptCode: 'Latn')], _es),
      ('the order of the list counts', [_es, _fr, _en], _es),
      ('a later choice, when the app has none before it', [_de, const Locale('es', 'MX'), _en], _es),
      ('English, when the app has none of them', [_de, const Locale('pt', 'BR')], _en),
      ('English, when the device names none', <Locale>[], _en),
    ]) {
      test(name, () => expect(startLanguage(null, device), expected));
    }
  });

  test('the remembered language comes before the list of the device', () {
    expect(startLanguage('es', [_fr]), _es);
  });

  test('a remembered language that the app does not have is passed over', () {
    expect(startLanguage('de', [_fr]), _fr);
  });

  test('without storage the app starts in the language of the device, and a choice still counts', () {
    final container = ProviderContainer.test(overrides: [deviceStorageProvider.overrideWithValue(const _Refused())]);
    expect(container.read(currentLanguageProvider), startLanguage(null, PlatformDispatcher.instance.locales));
    container.read(currentLanguageProvider.notifier).choose('fr');
    expect(container.read(currentLanguageProvider), _fr);
  });
}
