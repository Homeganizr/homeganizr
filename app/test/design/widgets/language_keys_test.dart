import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/l10n/language.dart';
import 'package:homeganizr/design/design.dart';

import '../support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('one key for each language of the app, named in itself', (tester) async {
    String? chosen;
    await pumpDesign(tester, LanguageKeys(legend: 'Language', value: 'en', onChanged: (code) => chosen = code));
    expect(languageNames.keys, [for (final locale in supportedLanguages) locale.languageCode]);
    await tester.tap(find.text('Français'));
    expect(chosen, 'fr');
    expect(tester.getSemantics(byId('choice.language.en')), isSemantics(isChecked: true));
  });

  testWidgets('small keys are as tall as a field', (tester) async {
    await pumpDesign(tester, LanguageKeys(legend: 'Language', value: 'en', small: true, onChanged: (_) {}));
    expect(tester.getSize(byId('choice.language.fr')).height, 44);
  });
}
