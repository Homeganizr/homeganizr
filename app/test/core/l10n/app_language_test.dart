import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/app.dart';
import 'package:homeganizr/core/l10n/l10n.dart';
import 'package:homeganizr/core/l10n/language.dart';

void main() {
  testWidgets('the app shows its texts in the chosen language, and changes them at once', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: HomeganizrApp()));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(HomeganizrApp)));
    String shown() => tester.element(find.byType(Navigator).first).l10n.localeName;

    for (final code in ['fr', 'es', 'en']) {
      container.read(currentLanguageProvider.notifier).choose(code);
      await tester.pumpAndSettle();
      expect(shown(), code);
    }
  });
}
