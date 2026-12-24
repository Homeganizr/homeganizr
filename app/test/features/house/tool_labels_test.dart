import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/l10n/gen/app_localizations.dart';
import 'package:homeganizr/features/house/tool_labels.dart';

/// The names of the tools that need a member, from the list that `mise run generate` writes from the contract.
final _names = RegExp(r'\{Name: "([a-z_]+)", Group:')
    .allMatches(File('../backend/internal/toolcatalog/catalog_gen.go').readAsStringSync())
    .map((match) => match[1]!)
    .toSet();

void main() {
  test('the list of the contract is found', () => expect(_names, contains('complete_occurrence')));

  for (final language in AppLocalizations.supportedLocales) {
    test('every tool of the contract has a plain name in ${language.languageCode}, and no name is left over', () {
      final labels = toolLabels(lookupAppLocalizations(language));
      expect(labels.keys.toSet(), _names);
      expect(labels.entries.where((label) => label.value.trim().isEmpty || label.value == label.key), isEmpty);
    });
  }

  test('a tool that this build does not know shows its technical name', () {
    expect(toolLabel(lookupAppLocalizations(AppLocalizations.supportedLocales.first), 'feed_cat'), 'feed_cat');
  });
}
