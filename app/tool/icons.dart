// Makes the icons and the launch images of the phone apps from assets/icon.svg of the repository root.
//
// The icon is a red square with round corners and the letter H. The letter is text in the SVG file, so it has no
// shape there: [_letter] holds the shape that web/icons/icon-512.png shows. iOS cuts the corners of an app icon and
// refuses transparency; Android cuts its adaptive icon too. The launch images and the icon of Android 7 are not cut,
// so they have the round corners.
//
// Run it only after a change of the icon: `dart run tool/icons.dart` in app/.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const source = '../assets/icon.svg';
const _ios = 'ios/Runner/Assets.xcassets';
const _android = 'android/app/src/main/res';

/// The size of the icon on the launch screens, in points and in dp.
const _launchSize = 96;

/// The three strokes of the H, in the units of the SVG file.
const _letter = [
  Rectangle<double>(22.4, 20.7, 4.2, 22.6),
  Rectangle<double>(37.4, 20.7, 4.2, 22.6),
  Rectangle<double>(26.6, 30, 10.8, 3.5),
];

typedef AppIcon = ({double size, double radius, int square, int letter});

/// What the SVG file says. It throws when the file no longer has the form that this script knows.
AppIcon readIcon(String svg) {
  final box = RegExp(r'viewBox="0 0 (\d+) \1"').firstMatch(svg);
  final square = RegExp(r'<rect width="(\d+)" height="\1" rx="(\d+)" fill="#([0-9a-f]{6})"/>').firstMatch(svg);
  final letter = RegExp(r'<text [^>]*fill="#([0-9a-f]{6})">H</text>').firstMatch(svg);
  if (box == null || square == null || letter == null || box[1] != '64' || square[1] != '64') {
    throw const FormatException('$source has a new form: change tool/icons.dart with it');
  }
  return (
    size: 64,
    radius: double.parse(square[2]!),
    square: int.parse(square[3]!, radix: 16),
    letter: int.parse(letter[1]!, radix: 16),
  );
}

void main() {
  final icon = readIcon(File(source).readAsStringSync());

  _write('$_ios/AppIcon.appiconset/AppIcon.png', drawIcon(icon, 1024, rounded: false));
  for (final (scale, suffix) in [(1, ''), (2, '@2x'), (3, '@3x')]) {
    _write('$_ios/LaunchImage.imageset/LaunchImage$suffix.png', drawIcon(icon, _launchSize * scale, rounded: true));
  }

  for (final (density, size) in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]) {
    _write('$_android/mipmap-$density/ic_launcher.png', drawIcon(icon, size, rounded: true));
  }
  // The visible part of an adaptive icon is the 72 dp in the middle of 108 dp.
  _write(
    '$_android/drawable/ic_launcher_foreground.xml',
    _vector(dp: 108, view: icon.size * 1.5, shift: icon.size / 4, [(_letterPath, icon.letter)]).codeUnits,
  );
  _write('$_android/drawable/ic_launcher_background.xml', _colour(icon.square).codeUnits);
  _write(
    '$_android/drawable/launch_icon.xml',
    _vector(dp: _launchSize, view: icon.size, shift: 0, [
      (_squarePath(icon), icon.square),
      (_letterPath, icon.letter),
    ]).codeUnits,
  );
}

void _write(String path, List<int> bytes) => File(path)
  ..createSync(recursive: true)
  ..writeAsBytesSync(bytes);

/// A PNG file of [pixels] by [pixels]: with [rounded] corners and transparency, or a full square without.
Uint8List drawIcon(AppIcon icon, int pixels, {required bool rounded}) {
  const samples = 8; // along each side of a pixel, for smooth edges
  final channels = rounded ? 4 : 3;
  final raw = BytesBuilder();
  for (var y = 0; y < pixels; y++) {
    final row = Uint8List(1 + pixels * channels); // the first byte names the filter: none
    for (var x = 0; x < pixels; x++) {
      var inSquare = 0, inLetter = 0;
      for (var i = 0; i < samples * samples; i++) {
        final point = Point(
          (x + (i % samples + 0.5) / samples) * icon.size / pixels,
          (y + (i ~/ samples + 0.5) / samples) * icon.size / pixels,
        );
        if (!rounded || _isInSquare(point, icon)) inSquare++;
        if (_letter.any((stroke) => stroke.containsPoint(point))) inLetter++;
      }
      final share = inLetter / (samples * samples);
      for (var channel = 0; channel < 3; channel++) {
        final shift = 16 - channel * 8;
        final back = icon.square >> shift & 0xFF, front = icon.letter >> shift & 0xFF;
        row[1 + x * channels + channel] = (back + (front - back) * share).round();
      }
      if (rounded) row[1 + x * channels + 3] = (255 * inSquare / (samples * samples)).round();
    }
    raw.add(row);
  }
  final header = ByteData(13)
    ..setUint32(0, pixels)
    ..setUint32(4, pixels)
    ..setUint8(8, 8) // bits
    ..setUint8(9, rounded ? 6 : 2); // RGBA or RGB
  return (BytesBuilder()
        ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        ..add(_chunk('IHDR', Uint8List.sublistView(header)))
        ..add(_chunk('IDAT', zlib.encode(raw.takeBytes())))
        ..add(_chunk('IEND', const [])))
      .takeBytes();
}

bool _isInSquare(Point<double> point, AppIcon icon) {
  final corner = Point(
    point.x.clamp(icon.radius, icon.size - icon.radius),
    point.y.clamp(icon.radius, icon.size - icon.radius),
  );
  return point.distanceTo(corner) <= icon.radius;
}

List<int> _chunk(String type, List<int> data) {
  final body = [...type.codeUnits, ...data];
  return [..._uint32(data.length), ...body, ..._uint32(_crc32(body))];
}

Uint8List _uint32(int value) => Uint8List.sublistView(ByteData(4)..setUint32(0, value));

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? crc >> 1 ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

String get _letterPath => [
  for (final stroke in _letter)
    'M${_number(stroke.left)},${_number(stroke.top)}h${_number(stroke.width)}v${_number(stroke.height)}'
        'h-${_number(stroke.width)}z',
].join();

String _squarePath(AppIcon icon) {
  final r = _number(icon.radius), side = _number(icon.size - 2 * icon.radius);
  return 'M$r,0h${side}a$r,$r 0,0 1 $r,${r}v${side}a$r,$r 0,0 1 -$r,${r}h-${side}a$r,$r 0,0 1 -$r,-${r}v-$side'
      'a$r,$r 0,0 1 $r,-${r}z';
}

String _number(double value) => value == value.roundToDouble() ? '${value.round()}' : value.toStringAsFixed(1);

String _hex(int colour) => '#${colour.toRadixString(16).padLeft(6, '0')}';

const _made = '<?xml version="1.0" encoding="utf-8"?>\n<!-- Made by tool/icons.dart. -->\n';

String _colour(int colour) =>
    '$_made<color xmlns:android="http://schemas.android.com/apk/res/android" android:color="${_hex(colour)}" />\n';

String _vector(List<(String path, int colour)> paths, {required int dp, required double view, required double shift}) =>
    '''
$_made<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="${dp}dp"
    android:height="${dp}dp"
    android:viewportWidth="${_number(view)}"
    android:viewportHeight="${_number(view)}">
    <group android:translateX="${_number(shift)}" android:translateY="${_number(shift)}">
${[for (final (path, colour) in paths) '        <path android:fillColor="${_hex(colour)}" android:pathData="$path" />'].join('\n')}
    </group>
</vector>
''';
