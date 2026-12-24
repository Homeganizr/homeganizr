import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/licences.dart';

void main() {
  testWidgets('the licence page has the licence of each bundled font', (tester) async {
    registerFontLicences();
    final fonts = (await tester.runAsync(() => LicenseRegistry.licenses.toList()))!;
    for (final name in ['Bungee', 'Silkscreen', 'Atkinson Hyperlegible', 'Noto fonts']) {
      final entry = fonts.singleWhere((licence) => licence.packages.contains(name));
      expect(entry.paragraphs.map((p) => p.text).join(' '), contains('SIL OPEN FONT LICENSE'), reason: name);
    }
  });
}
