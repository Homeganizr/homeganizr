// Makes the TrueType files in assets/fonts from the WOFF files of the npm packages that the React app uses.
//
// A WOFF file (version 1) is a TrueType file whose tables are compressed one by one. Flutter reads TrueType on every
// platform, so this script unpacks the tables and writes them back unchanged. The glyphs are the same bytes.
//
// Run it only to take a new version of a font: `dart run tool/fonts.dart` in app/, after `mise run setup:web`.
import 'dart:io';
import 'dart:typed_data';

const _packages = '../web/node_modules/@fontsource';

/// The files that web/src/main.tsx imports, and nothing else.
const _fonts = {
  'bungee': ['bungee-latin-400-normal'],
  'silkscreen': ['silkscreen-latin-400-normal', 'silkscreen-latin-700-normal'],
  'atkinson-hyperlegible': [
    'atkinson-hyperlegible-latin-400-normal',
    'atkinson-hyperlegible-latin-700-normal',
    'atkinson-hyperlegible-latin-ext-400-normal',
    'atkinson-hyperlegible-latin-ext-700-normal',
  ],
};

void main() {
  final out = Directory('assets/fonts')..createSync(recursive: true);
  for (final MapEntry(key: family, value: files) in _fonts.entries) {
    for (final name in files) {
      final woff = File('$_packages/$family/files/$name.woff').readAsBytesSync();
      File('${out.path}/$name.ttf').writeAsBytesSync(woffToTrueType(woff));
    }
    File('$_packages/$family/LICENSE').copySync('${out.path}/$family-LICENSE.txt');
  }
}

/// The TrueType file inside [woff]. See https://www.w3.org/TR/WOFF/ for the layout.
Uint8List woffToTrueType(Uint8List woff) {
  final source = ByteData.sublistView(woff);
  if (source.getUint32(0) != 0x774F4646) {
    throw const FormatException('Not a WOFF file');
  }
  final flavour = source.getUint32(4);
  final count = source.getUint16(12);

  final tables = <({int tag, int checksum, Uint8List bytes})>[];
  for (var i = 0; i < count; i++) {
    final entry = 44 + i * 20;
    final offset = source.getUint32(entry + 4);
    final packed = source.getUint32(entry + 8);
    final length = source.getUint32(entry + 12);
    final stored = Uint8List.sublistView(woff, offset, offset + packed);
    final bytes = packed < length ? Uint8List.fromList(zlib.decode(stored)) : stored;
    if (bytes.length != length) {
      throw const FormatException('A table has the wrong length');
    }
    tables.add((tag: source.getUint32(entry), checksum: source.getUint32(entry + 16), bytes: bytes));
  }

  final log2 = count.bitLength - 1;
  final searchRange = (1 << log2) * 16;
  final header = ByteData(12 + count * 16)
    ..setUint32(0, flavour)
    ..setUint16(4, count)
    ..setUint16(6, searchRange)
    ..setUint16(8, log2)
    ..setUint16(10, count * 16 - searchRange);
  final body = BytesBuilder();
  for (final (i, table) in tables.indexed) {
    final entry = 12 + i * 16;
    header
      ..setUint32(entry, table.tag)
      ..setUint32(entry + 4, table.checksum)
      ..setUint32(entry + 8, header.lengthInBytes + body.length)
      ..setUint32(entry + 12, table.bytes.length);
    body
      ..add(table.bytes)
      ..add(Uint8List((4 - table.bytes.length % 4) % 4));
  }
  return (BytesBuilder()
        ..add(Uint8List.sublistView(header))
        ..add(body.takeBytes()))
      .takeBytes();
}
