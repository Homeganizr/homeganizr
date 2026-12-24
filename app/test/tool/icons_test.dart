import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/icons.dart';

const _reason = 'run `dart run tool/icons.dart`';

/// The width of a PNG file, and whether it can be transparent.
(int, bool) _read(String path) {
  final header = ByteData.sublistView(File(path).readAsBytesSync());
  return (header.getUint32(16), header.getUint8(25) == 6);
}

void main() {
  test('the script still knows the form of the icon', () {
    final icon = readIcon(File(source).readAsStringSync());
    final colour = File('android/app/src/main/res/drawable/ic_launcher_background.xml').readAsStringSync();
    expect(colour, contains('"#${icon.square.toRadixString(16)}"'), reason: _reason);
  });

  test('the icon of iOS is one full square: Apple refuses transparency', () {
    expect(_read('ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon.png'), (1024, false), reason: _reason);
  });

  test('the other images have their size', () {
    const launch = 'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage';
    expect(_read('$launch.png'), (96, true));
    expect(_read('$launch@2x.png'), (192, true));
    expect(_read('$launch@3x.png'), (288, true));
    for (final (density, size) in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]) {
      expect(_read('android/app/src/main/res/mipmap-$density/ic_launcher.png'), (size, true));
    }
  });
}
