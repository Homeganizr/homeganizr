// Keeps copies of the web engine's fallback fonts in web/fallback_fonts, so that the app never asks Google for one.
//
// Flutter draws text itself and cannot use the fonts of the computer. When a text needs a character that the app's
// fonts do not have, such as an emoji in a task's name, the engine loads a font from `fontFallbackBaseUrl`
// (web/flutter_bootstrap.js). The names of those files belong to one version of Flutter: after a change of version,
// test/tool/fallback_fonts_test.dart fails until this script has run.
//
// Run it only then: `dart run tool/fallback_fonts.dart` in app/. It downloads the files from Google Fonts.
import 'dart:io';

const folder = 'web/fallback_fonts';
const _source = 'https://fonts.gstatic.com/s/';

/// Emoji, symbols, and the Latin, Greek and Cyrillic scripts: about 3 MB, loaded piece by piece and only when needed.
/// A character of another script shows as a box. All the engine's fonts together are far larger.
final _wanted = RegExp(r'^Noto (Color Emoji \d+|Sans Symbols|Sans Symbols 2 \d+|Sans)$');

/// The addresses of the wanted fonts, below the base address, for the Flutter SDK in [flutterRoot].
List<String> fallbackFonts(String flutterRoot) {
  final table = File('$flutterRoot/engine/src/flutter/lib/web_ui/lib/src/engine/font_fallback_data.dart');
  return [
    for (final match in RegExp(r"'(Noto [^']+)',\s*'([^']+)'").allMatches(table.readAsStringSync()))
      if (_wanted.hasMatch(match[1]!)) match[2]!,
  ];
}

Future<void> main() async {
  // <flutter>/bin/cache/dart-sdk/bin/dart
  final flutterRoot = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
  final fonts = fallbackFonts(flutterRoot);
  if (Directory(folder).existsSync()) Directory(folder).deleteSync(recursive: true);
  final client = HttpClient();
  for (final font in fonts) {
    final response = await (await client.getUrl(Uri.parse('$_source$font'))).close();
    if (response.statusCode != 200) throw HttpException('${response.statusCode} for $font');
    final file = File('$folder/$font');
    file.parent.createSync(recursive: true);
    await response.pipe(file.openWrite());
  }
  client.close();
  stdout.writeln('${fonts.length} fonts in $folder');
}
