import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A raw colour: a [Color] made from numbers, a colour of Material's swatches, a hexadecimal colour in a string, or a
/// colour of the palette in the place of a role.
final _raw = RegExp(
  r'''\bColor\s*(?:\.from\w*\s*)?\(|\b(?:Material|Cupertino)?Colors\.\w+|\bHS[LV]Color\b|['"]#[0-9a-fA-F]{3,8}['"]|\.palette\b''',
);

final _comment = RegExp(r'//.*$', multiLine: true);

List<String> _offences(String source) => [
  for (final match in _raw.allMatches(source.replaceAll(_comment, ''))) match.group(0)!,
];

void main() {
  test('only the tokens hold a raw colour', () {
    final found = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = file.path;
      if (!path.endsWith('.dart') || path.contains('/gen/') || path.endsWith('lib/design/tokens.dart')) continue;
      found.addAll(_offences(file.readAsStringSync()).map((offence) => '$path: $offence'));
    }
    expect(found, isEmpty, reason: 'Use a role of context.colors, or add one to lib/design/tokens.dart.');
  });

  test('it sees each way to write one, and leaves the rest', () {
    expect(_offences('color: const Color(0xFF07061A)'), hasLength(1));
    expect(_offences('color: Color.fromRGBO(1, 2, 3, 1)'), hasLength(1));
    expect(_offences('color: Colors.red'), hasLength(1));
    expect(_offences('color: Colors.red.shade200'), hasLength(1));
    expect(_offences('HSLColor.fromAHSL(1, 2, 3, 4)'), hasLength(1));
    expect(_offences("final face = '#ff2e9a';"), hasLength(1));
    expect(_offences('color: context.colors.palette.cyan'), hasLength(1));
    expect(_offences('color: context.colors.actionFace'), isEmpty);
    expect(_offences('const ArcadeColors()'), isEmpty);
    expect(_offences('final Color face; Color.lerp;'), isEmpty);
    expect(_offences('// Colors.red'), isEmpty);
  });
}
