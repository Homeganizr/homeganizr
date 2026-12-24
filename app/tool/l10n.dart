// Makes the ARB files that `flutter gen-l10n` reads.
//
// The source of the texts is the React app's catalogues, web/src/locales/<language>.json. A text that only this app
// needs is in lib/**/l10n/<language>.json, in the same format. app/README.md says how to add one.
import 'dart:convert';
import 'dart:io';

/// The first language is the source: the others have its keys, its variables and its tags.
const languages = ['en', 'fr', 'es'];

const _shared = '../web/src/locales';
const _output = 'lib/core/l10n/gen';

/// Around the name of a tag in a converted text. They are private-use characters and not `<` and `>`, so that a name
/// that a person typed cannot be taken for a tag. lib/core/l10n/rich_text.dart reads them.
const tagOpen = '\uE000';
const tagClose = '\uE001';
const tagEnd = '\uE002';

const _pluralForms = {'zero': '=0', 'one': 'one', 'two': 'two', 'few': 'few', 'many': 'many', 'other': 'other'};

void main() {
  final own = Directory('lib').listSync(recursive: true).whereType<File>().map((file) => file.path).toList()..sort();
  final catalogues = {
    for (final language in languages)
      language: [
        (name: '$_shared/$language.json', text: File('$_shared/$language.json').readAsStringSync()),
        for (final path in own)
          if (path.endsWith('/l10n/$language.json')) (name: path, text: File(path).readAsStringSync()),
      ],
  };
  final Map<String, String> files;
  try {
    files = convert(catalogues);
  } on CatalogueException catch (error) {
    stderr.writeln('The catalogues cannot be converted:\n${error.problems.map((p) => '  $p').join('\n')}');
    exit(1);
  }
  Directory(_output).createSync(recursive: true);
  for (final MapEntry(key: language, value: text) in files.entries) {
    File('$_output/app_$language.arb').writeAsStringSync(text);
  }
}

class CatalogueException implements Exception {
  CatalogueException(this.problems);
  final List<String> problems;

  @override
  String toString() => problems.join('\n');
}

typedef Catalogue = ({String name, String text});

/// `screens.now.title` becomes `screensNowTitle`, and `agents.tools.create_item` becomes `agentsToolsCreateItem`.
String dartName(String key) {
  final [first, ...rest] = key.split(RegExp('[._-]'));
  return [first, for (final part in rest) part.substring(0, 1).toUpperCase() + part.substring(1)].join();
}

/// The ARB file of each language. Throws a [CatalogueException] that lists every problem.
Map<String, String> convert(Map<String, List<Catalogue>> catalogues) {
  final problems = <String>[];
  final byLanguage = {
    for (final language in languages) language: _read(language, catalogues[language] ?? const [], problems),
  };
  final source = byLanguage[languages.first]!;

  for (final MapEntry(key: language, value: messages) in byLanguage.entries) {
    for (final MapEntry(:key, value: message) in messages.entries) {
      message.lostInForms.forEach((form, lost) => problems.add('$language: ${key}_$form lacks the variables $lost'));
      final original = source[key];
      if (message.isPlural && original != null && original.showsCount && !message.showsCount) {
        problems.add('$language: ${key}_other lacks the variable count');
      }
    }
  }

  final names = <String, String>{};
  for (final key in source.keys) {
    final other = names[dartName(key)];
    if (other != null) problems.add('$key and $other both become ${dartName(key)}');
    names[dartName(key)] = key;
  }

  for (final MapEntry(key: language, value: messages) in byLanguage.entries.skip(1)) {
    for (final key in source.keys) {
      if (!messages.containsKey(key)) problems.add('$language: $key is missing');
    }
    for (final MapEntry(:key, value: message) in messages.entries) {
      final original = source[key];
      if (original == null) {
        problems.add('$language: $key is not in ${languages.first}');
        continue;
      }
      if (message.isPlural != original.isPlural) problems.add('$language: $key is a plural in one language only');
      if (!_same(message.variables, original.variables)) {
        problems.add(
          '$language: $key has the variables ${message.variables}, and ${languages.first} has ${original.variables}',
        );
      }
      if (!_same(message.tags, original.tags)) {
        problems.add('$language: $key has the tags ${message.tags}, and ${languages.first} has ${original.tags}');
      }
    }
  }
  if (problems.isNotEmpty) throw CatalogueException(problems);

  return {
    for (final language in languages)
      language:
          '${const JsonEncoder.withIndent('  ').convert({
            '@@locale': language,
            for (final key in source.keys) ...{
              dartName(key): byLanguage[language]![key]!.icu,
              if (language == languages.first) '@${dartName(key)}': {'description': key, if (source[key]!.parameters.isNotEmpty) 'placeholders': source[key]!.parameters},
            },
          })}\n',
  };
}

bool _same(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);

/// One text: its plural forms, or the form `other` alone.
class _Message {
  _Message(this.forms, {required this.isPlural});

  final Map<String, String> forms;
  final bool isPlural;

  static final _variable = RegExp(r'\{\{(\w+)\}\}');
  static final _tag = RegExp(r'<(/?)(\w+)>');

  /// Without `count` in a plural: a form such as "one tool" does not need to show it.
  late final Set<String> variables = {
    for (final text in forms.values)
      for (final match in _variable.allMatches(text))
        if (!isPlural || match[1] != 'count') match[1]!,
  };

  /// The variables that some forms of a plural have and others lack.
  Map<String, Set<String>> get lostInForms => {
    for (final MapEntry(key: form, value: text) in forms.entries)
      if (variables.difference({for (final match in _variable.allMatches(text)) match[1]!}) case final lost
          when lost.isNotEmpty)
        form: lost,
  };

  /// Whether the forms that stand for many different numbers say which one it is.
  bool get showsCount =>
      ['few', 'many', 'other'].map((form) => forms[form]).nonNulls.every((text) => text.contains('{{count}}'));

  late final Set<String> tags = {
    for (final text in forms.values)
      for (final match in _tag.allMatches(text)) match[2]!,
  };

  /// Every variable is a String, so that the caller writes a number or a date the way the language does.
  Map<String, Object> get parameters => {
    if (isPlural) 'count': {'type': 'int'},
    for (final name in variables) name: {'type': 'String'},
  };

  String get icu {
    if (!isPlural) return _convert(forms['other']!);
    final parts = [for (final MapEntry(:key, :value) in forms.entries) '${_pluralForms[key]}{${_convert(value)}}'];
    return '{count, plural, ${parts.join(' ')}}';
  }

  static String _convert(String text) => text
      .replaceAllMapped(_variable, (match) => '{${match[1]}}')
      .replaceAllMapped(_tag, (match) => '${match[1]!.isEmpty ? tagOpen : tagEnd}${match[2]}$tagClose');
}

Map<String, _Message> _read(String language, List<Catalogue> files, List<String> problems) {
  final texts = <String, String>{};
  for (final file in files) {
    void add(String prefix, Map<String, Object?> node) {
      for (final MapEntry(key: name, :value) in node.entries) {
        final key = '$prefix$name';
        switch (value) {
          case final Map<String, Object?> child:
            add('$key.', child);
          case final String text when texts.containsKey(key):
            problems.add('$language: $key is in two files; the second is ${file.name} ("$text")');
          case final String text:
            texts[key] = text;
          default:
            problems.add('$language: $key is not a text');
        }
      }
    }

    final Object? content = jsonDecode(file.text);
    if (content is Map<String, Object?>) {
      add('', content);
    } else {
      problems.add('$language: ${file.name} is not an object');
    }
  }

  final messages = <String, _Message>{};
  for (final key in texts.keys) {
    final text = _withNested(key, texts, problems, language);
    final (base, form) = _plural(key, texts);
    (messages[base] ??= _Message({}, isPlural: form != null)).forms[form ?? 'other'] = text;
    _check(language, key, text, problems);
  }
  return messages;
}

/// Splits `find.count_one` into its key and its plural form. `agents.tools.get_one` is no plural, because
/// `agents.tools.get_other` does not exist.
(String, String?) _plural(String key, Map<String, String> texts) {
  final cut = key.lastIndexOf('_');
  if (cut > 0) {
    final base = key.substring(0, cut);
    final form = key.substring(cut + 1);
    if (_pluralForms.containsKey(form) && texts.containsKey('${base}_other')) return (base, form);
  }
  return (key, null);
}

final _nested = RegExp(r'\$t\(([\w.-]+)\)');

/// Puts the text of `other.key` in the place of `$t(other.key)`.
String _withNested(
  String key,
  Map<String, String> texts,
  List<String> problems,
  String language, [
  Set<String> above = const {},
]) {
  return texts[key]!.replaceAllMapped(_nested, (match) {
    final inner = match[1]!;
    if (!texts.containsKey(inner) || inner == key || above.contains(inner)) {
      problems.add('$language: $key uses \$t($inner), which is missing or uses $key itself');
      return '';
    }
    return _withNested(inner, texts, problems, language, {...above, key});
  });
}

/// Refuses what this script would convert wrongly.
void _check(String language, String key, String text, List<String> problems) {
  final rest = text.replaceAll(_Message._variable, '').replaceAll(_Message._tag, '');
  if (rest.contains(RegExp(r'[{}]|\$t\('))) problems.add('$language: $key uses i18next syntax that is not supported');
  if (rest.contains(RegExp('[<>]'))) problems.add('$language: $key has a broken tag');
  final open = <String>[];
  for (final match in _Message._tag.allMatches(text)) {
    if (match[1]!.isEmpty) {
      open.add(match[2]!);
    } else if (open.isEmpty || open.removeLast() != match[2]) {
      problems.add('$language: $key closes <${match[2]}> in the wrong place');
      return;
    }
  }
  if (open.isNotEmpty) problems.add('$language: $key does not close <${open.last}>');
}
