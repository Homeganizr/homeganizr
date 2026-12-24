import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/l10n.dart';

/// The texts of each language by their Dart name. `convert` refuses a key, a plural form, a variable or a tag that a
/// language lacks or has too much, so these tests fail then too.
final _texts = {
  for (final MapEntry(key: language, :value) in convert({
    for (final language in languages) language: File('l10n/$language.json').readAsStringSync(),
  }).entries)
    language: {
      for (final MapEntry(:key, :value) in (jsonDecode(value) as Map<String, Object?>).entries)
        if (value is String && !key.startsWith('@')) key: value,
    },
};

/// The hand-written code of the app, without its comments.
final _code = {
  for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
    if (file.path.endsWith('.dart') && !file.path.contains('/gen/') && !file.path.contains(RegExp(r'\.\w+\.dart$')))
      file.path: file.readAsStringSync().replaceAll(RegExp(r'(?<!:)//.*'), ''),
};

void main() {
  test('every text is used by some code', () {
    final words = {for (final source in _code.values) ...RegExp(r'\w+').allMatches(source).map((match) => match[0])};
    final unused = _texts['en']!.keys.where((name) => !words.contains(name));
    expect(unused, isEmpty, reason: 'Remove these texts from the three files of l10n/, or use them.');
  });

  // A letter that a font lacks comes from the fallback family: it can be read, but it does not look like its neighbours.
  for (final font in ['bungee-latin-400', 'silkscreen-latin-400', 'silkscreen-latin-700']) {
    test('$font has every letter of the texts, and their capitals', () {
      final letters = _letters(File('assets/fonts/$font-normal.ttf').readAsBytesSync());
      final missing = {
        for (final MapEntry(key: language, value: texts) in _texts.entries)
          for (final MapEntry(key: name, value: text) in texts.entries)
            for (final rune in _drawn(text).runes)
              if (!letters.contains(rune)) '${String.fromCharCode(rune)} (${rune.toRadixString(16)}), $language: $name',
      };
      expect(missing, isEmpty);
    });
  }

  test('a widget has no words of its own', () {
    final found = [
      for (final MapEntry(key: path, value: source) in _code.entries)
        // The component sheet is for developers, and in English only.
        if (!path.contains('/components_sheet/'))
          for (final words in _literalWords(source))
            if (!const {'HOME', 'GANIZR', 'Homeganizr'}.contains(words)) '$path: $words',
    ];
    expect(found, isEmpty, reason: 'Put the words in l10n/ and read them from context.l10n.');
  });

  test('it finds words in a widget, and leaves values and the rest', () {
    expect(_literalWords("ArcadeText('Save it')"), ['Save it']);
    expect(_literalWords('Text(\n  "Save"'), ['Save']);
    expect(_literalWords(r"TextSpan(text: '$name left')"), [r'$name left']);
    expect(_literalWords("ArcadeButton(id: 'save', label: 'Save')"), ['Save']);
    expect(_literalWords(r"ArcadeText('$day · ${format.day(date)}')"), isEmpty);
    expect(_literalWords("ArcadeButton(id: 'save', label: context.l10n.itemSave)"), isEmpty);
  });
}

/// The letters that a screen can draw of [text], as it is and in capitals.
String _drawn(String text) {
  final plain = text
      .replaceAll(RegExp('[$tagOpen$tagEnd]\\w+$tagClose'), '')
      .replaceAll(RegExp(r'\{count, plural,|\b(one|many|other)\{|\{\w+\}|[{}]'), '');
  return (plain + plain.toUpperCase()).replaceAll('\n', '');
}

/// Words written in the code where a widget shows them or a screen reader says them.
final _literal = RegExp(
  r'(?:\bText|\bArcadeText|\bHeading|\bSmallLabel)\(\s*' // the first argument
  r'''(['"])(.*?)\1'''
  r'|\b(?:text|label|title|sub|eyebrow|hint|note|placeholder|caption|tooltip|semanticsLabel|barLabel|keepLabel|confirmLabel|failedText):\s*'
  r'''(['"])(.*?)\3''',
);
final _values = RegExp(r'\$\{[^}]*\}|\$\w+|\\.'); // Also `\n`.
final _word = RegExp(r'\p{L}{2}', unicode: true);

List<String> _literalWords(String source) => [
  for (final match in _literal.allMatches(source))
    if ((match[2] ?? match[4])! case final words when words.replaceAll(_values, '').contains(_word)) words,
];

/// The characters that a TrueType font has a drawing for, from its `cmap` table (format 4 or 12).
/// https://learn.microsoft.com/en-us/typography/opentype/spec/cmap
Set<int> _letters(Uint8List font) {
  final data = ByteData.sublistView(font);
  final cmap = [
    for (var i = 0; i < data.getUint16(4); i++)
      if (ascii.decode(font.sublist(12 + i * 16, 16 + i * 16)) == 'cmap') data.getUint32(20 + i * 16),
  ].single;
  final found = <int>{};
  for (var i = 0; i < data.getUint16(cmap + 2); i++) {
    final record = cmap + 4 + i * 8;
    final (platform, encoding) = (data.getUint16(record), data.getUint16(record + 2));
    if (platform != 0 && !(platform == 3 && (encoding == 1 || encoding == 10))) continue; // Not Unicode.
    final table = cmap + data.getUint32(record + 4);
    switch (data.getUint16(table)) {
      case 4:
        final size = data.getUint16(table + 6); // Two bytes for each segment, in each of four lists.
        for (var segment = table + 14; segment < table + 14 + size; segment += 2) {
          final start = data.getUint16(segment + 2 + size);
          final delta = data.getUint16(segment + 2 + size * 2);
          final rangeAt = segment + 2 + size * 3;
          final range = data.getUint16(rangeAt);
          for (var code = start; code <= data.getUint16(segment) && code != 0xFFFF; code++) {
            final glyph = range == 0 ? code : data.getUint16(rangeAt + range + (code - start) * 2);
            if (glyph != 0 && (glyph + delta) & 0xFFFF != 0) found.add(code);
          }
        }
      case 12:
        for (var group = table + 16; group < table + 16 + data.getUint32(table + 12) * 12; group += 12) {
          for (var code = data.getUint32(group); code <= data.getUint32(group + 4); code++) {
            if (data.getUint32(group + 8) + code - data.getUint32(group) != 0) found.add(code);
          }
        }
    }
  }
  return found;
}
