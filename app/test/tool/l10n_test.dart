import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/l10n.dart';

/// Converts one catalogue for each language. French and Spanish repeat English unless the test gives them.
Map<String, Map<String, Object?>> converted(
  Map<String, Object?> en, {
  Map<String, Object?>? fr,
  Map<String, Object?>? es,
  Map<String, Object?>? own,
}) {
  final files = convert({
    for (final (language, content) in [('en', en), ('fr', fr ?? en), ('es', es ?? en)])
      language: [
        (name: '$language.json', text: jsonEncode(content)),
        if (own != null) (name: 'lib/features/x/l10n/$language.json', text: jsonEncode(own)),
      ],
  });
  return files.map((language, text) => MapEntry(language, jsonDecode(text) as Map<String, Object?>));
}

Matcher failsWith(String part) =>
    throwsA(isA<CatalogueException>().having((e) => e.problems, 'problems', contains(contains(part))));

void main() {
  test('nested keys become one name', () {
    final arb = converted({
      'screens': {
        'now': {'title': 'Now'},
      },
      'agents.tools': {'create_item': 'Add'},
    });
    expect(arb['fr'], {'@@locale': 'fr', 'screensNowTitle': 'Now', 'agentsToolsCreateItem': 'Add'});
    expect(arb['en']!['@screensNowTitle'], {'description': 'screens.now.title'});
  });

  test('variables become placeholders', () {
    final arb = converted({'a': "{{one}}'s {{two}}"});
    expect(arb['en']!['a'], "{one}'s {two}");
    expect(arb['en']!['@a'], {
      'description': 'a',
      'placeholders': {
        'one': {'type': 'String'},
        'two': {'type': 'String'},
      },
    });
  });

  test('plural forms become one message, with the forms of each language', () {
    final arb = converted(
      {'n_one': '{{count}} tool at {{place}}', 'n_other': '{{count}} tools at {{place}}'},
      fr: {
        'n_one': 'un outil, {{place}}',
        'n_many': '{{count}} d’outils, {{place}}',
        'n_other': '{{count}} outils, {{place}}',
      },
    );
    expect(arb['en']!['n'], '{count, plural, one{{count} tool at {place}} other{{count} tools at {place}}}');
    expect(
      arb['fr']!['n'],
      '{count, plural, one{un outil, {place}} many{{count} d’outils, {place}} other{{count} outils, {place}}}',
    );
    expect((arb['en']!['@n']! as Map)['placeholders'], {
      'count': {'type': 'int'},
      'place': {'type': 'String'},
    });
  });

  test('a key that only looks like a plural form is a key', () {
    expect(converted({'get_one': 'x'})['en']!['getOne'], 'x');
  });

  test('a text inside another text is written out', () {
    expect(
      converted({
        'a': r'See $t(b.c).',
        'b': {'c': 'Things'},
      })['en']!['a'],
      'See Things.',
    );
    expect(() => converted({'a': r'$t(b)', 'b': r'$t(a)'}), failsWith(r'uses $t('));
    expect(() => converted({'a': r'$t(b)'}), failsWith(r'uses $t(b)'));
  });

  test('tags become marks that nobody can type', () {
    expect(converted({'a': 'As <b>{{name}}</b>'})['en']!['a'], 'As ${tagOpen}b$tagClose{name}${tagEnd}b$tagClose');
  });

  test('a language without a key fails, and so does a key that English lacks', () {
    expect(() => converted({'a': 'x', 'b': 'y'}, fr: {'a': 'x'}), failsWith('fr: b is missing'));
    expect(() => converted({'a': 'x'}, es: {'a': 'x', 'c': 'z'}), failsWith('es: c is not in en'));
    expect(() => converted({'n_one': '1', 'n_other': '2'}, fr: {'n': '2'}), failsWith('fr: n is a plural in one'));
  });

  test('different variables or tags fail', () {
    expect(() => converted({'a': '{{x}}'}, fr: {'a': '{{y}}'}), failsWith('fr: a has the variables'));
    expect(() => converted({'a': '{{x}}'}, es: {'a': 'x'}), failsWith('es: a has the variables'));
    expect(() => converted({'a': '<b>x</b>'}, fr: {'a': 'x'}), failsWith('fr: a has the tags'));
  });

  test('a plural that loses a variable in one of its forms fails', () {
    const en = {'n_one': 'one tool at {{place}}', 'n_other': '{{count}} tools at {{place}}'};
    expect(() => converted(en), returnsNormally);
    expect(() => converted({...en, 'n_one': 'one tool'}), failsWith('en: n_one lacks the variables {place}'));
    expect(() => converted(en, fr: {...en, 'n_many': '{{count}} outils'}), failsWith('fr: n_many lacks the variables'));
    expect(
      () => converted(en, es: {...en, 'n_other': 'x {{place}}'}),
      failsWith('es: n_other lacks the variable count'),
    );
  });

  test('syntax that would be converted wrongly fails', () {
    for (final text in ['{x}', '{{x, number}}', '{{- x}}', r'$t(a, {"count": 1})']) {
      expect(() => converted({'a': text}), failsWith('not supported'), reason: text);
    }
    expect(() => converted({'a': '<b>x'}), failsWith('does not close <b>'));
    expect(() => converted({'a': '<b><i>x</b></i>'}), failsWith('wrong place'));
    expect(() => converted({'a': 'x < y'}), failsWith('broken tag'));
    expect(() => converted({'a': 1}), failsWith('not a text'));
  });

  test("a feature's own texts join the shared ones and cannot replace them", () {
    expect(converted({'a': 'x'}, own: {'b': 'y'})['es']!['b'], 'y');
    expect(() => converted({'a': 'x'}, own: {'a': 'y'}), failsWith('a is in two files'));
    expect(() => converted({'a.b': 'x'}, own: {'a_b': 'y'}), failsWith('both become aB'));
  });
}
