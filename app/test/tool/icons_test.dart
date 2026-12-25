import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/icons.dart';

/// The width and the colour type of a PNG file, and its pixels. The compressed bytes can differ between computers.
(int, int, List<int>) _png(List<int> bytes) {
  final file = Uint8List.fromList(bytes), data = ByteData.sublistView(file);
  const afterHeader = 33;
  final length = data.getUint32(afterHeader);
  return (
    data.getUint32(16),
    data.getUint8(25),
    zlib.decode(Uint8List.sublistView(file, afterHeader + 8, afterHeader + 8 + length)),
  );
}

void main() {
  const appIcon = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';

  test('every icon matches its source in assets/', () {
    makeIcons().forEach((path, bytes) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path is missing: run `mise run app:icons`');
      final committed = file.readAsBytesSync();
      final isSame = path.endsWith('.png')
          ? _same(_png(committed), _png(bytes))
          : utf8.decode(committed) == utf8.decode(bytes);
      expect(isSame, isTrue, reason: '$path does not match assets/: run `mise run app:icons`');
    });
  });

  test('a source with something the script does not draw is refused', () {
    for (final name in ['icon.svg', 'icon-foreground.svg', 'icon-tinted.svg']) {
      final svg = File('../assets/$name').readAsStringSync();
      void parse(String from, String to) {
        expect(svg, contains(from));
        Artwork.parse(name, svg.replaceFirst(from, to));
      }

      parse('', '');
      expect(() => parse('</svg>', '<circle cx="1" cy="1" r="1" fill="#ffffff"/></svg>'), throwsFormatException);
      expect(() => parse('height="30"', 'height="30.5"'), throwsFormatException);
      expect(() => parse('y="630"', 'y="570"'), throwsFormatException, reason: 'overlapping stripes');
      expect(() => parse('L612 354', 'L612 354 620 360'), throwsFormatException);
      expect(() => parse('L762 480', 'L1000 480'), throwsFormatException, reason: 'a house outside the sun');
    }
  });

  test('iOS has its three looks in the form Apple asks for', () {
    const grey = 0, opaque = 2, transparent = 6;
    final images = (jsonDecode(File('$appIcon/Contents.json').readAsStringSync()) as Map)['images'] as List;
    final looks = <String, (int, int)>{};
    for (final image in images.cast<Map<String, dynamic>>()) {
      final appearances = (image['appearances'] as List?)?.cast<Map<String, dynamic>>();
      final (width, type, _) = _png(File('$appIcon/${image['filename']}').readAsBytesSync());
      looks[appearances?.single['value'] as String? ?? 'any'] = (width, type);
    }
    expect(looks, {'any': (1024, opaque), 'dark': (1024, transparent), 'tinted': (1024, grey)});
  });

  test('the page and the manifest of the web name files that exist', () {
    final manifest = jsonDecode(File('web/manifest.json').readAsStringSync()) as Map;
    final names = [
      for (final icon in manifest['icons'] as List) (icon as Map)['src'] as String,
      for (final link in RegExp('href="(icons/[^"]+)"').allMatches(File('web/index.html').readAsStringSync())) link[1]!,
    ];
    expect(names, hasLength(6));
    for (final name in names) {
      expect(makeIcons().keys, contains('web/$name'));
    }
  });
}

bool _same((int, int, List<int>) a, (int, int, List<int>) b) =>
    a.$1 == b.$1 && a.$2 == b.$2 && a.$3.length == b.$3.length && !a.$3.indexed.any((byte) => byte.$2 != b.$3[byte.$1]);
