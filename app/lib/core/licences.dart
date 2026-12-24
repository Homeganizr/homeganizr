import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _fonts = {
  'Bungee': 'bungee',
  'Silkscreen': 'silkscreen',
  'Atkinson Hyperlegible': 'atkinson-hyperlegible',
  // web/fallback_fonts
  'Noto fonts': 'noto',
};

/// Adds the licences of the bundled fonts to the licence page. Those of the packages are there already.
void registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final MapEntry(key: name, value: file) in _fonts.entries) {
      yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString('assets/fonts/$file-LICENSE.txt'));
    }
  });
}
