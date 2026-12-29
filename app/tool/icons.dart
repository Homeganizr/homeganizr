// Makes every icon of the app from the SVG files in assets/ of the repository root: iOS, Android and web.
//
// - icon.svg is the app icon: a full opaque square.
// - icon-foreground.svg is the sun alone, with the stripes and the house cut out: the dark look of iOS, the front
//   layer of Android's adaptive icon, and the launch screens.
// - icon-tinted.svg is the same in grey, for the looks where the phone gives the colour.
// - icon-favicon.svg is icon.svg drawn on the 16 pixels of a browser tab.
//
// The script reads only the SVG that these files use: a sky, a sun, stripes, and a house of straight lines.
//
// Run it after a change of a file: `mise run app:icons`. test/tool/icons_test.dart fails until then.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _sources = '../assets';
const _ios = 'ios/Runner/Assets.xcassets';
const _android = 'android/app/src/main/res';
const _web = 'web/icons';

/// The size of the picture on the launch screens, in points and in dp.
const _launchSize = 96;

/// The width of the sun on Android's adaptive icon, in dp. Every phone shows the circle of 66 dp in the middle.
const _adaptiveSun = 56;

/// The corners of the icon where the system does not cut them, as a part of its width.
const _cornerRadius = 14 / 64;

typedef Ring = List<Point<double>>;
typedef Fade = ({int top, int bottom});

/// Where a shape begins and ends on the horizontal line at [y]: an even number of places, from left to right.
typedef _Spans = List<double> Function(double y);

/// What one SVG file shows.
class Artwork {
  Artwork._({
    required this.size,
    required this.sky,
    required this.sun,
    required this.centre,
    required this.radius,
    required this.stripes,
    required this.stripeColour,
    required this.house,
    required this.houseColour,
  });

  /// What the SVG file [name] in assets/ says. Throws when it holds anything that this script does not draw.
  factory Artwork.parse(String name, String svg) {
    var rest = svg;
    Never refuse(String reason) => throw FormatException('assets/$name: $reason. Change tool/icons.dart with it');
    Match take(String pattern) {
      final found = RegExp(pattern).firstMatch(rest) ?? refuse('nothing matches $pattern');
      rest = rest.replaceRange(found.start, found.end, '');
      return found;
    }

    Fade fade(String id) {
      final found = take(
        '<linearGradient id="$id" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#([0-9a-f]{6})"/>'
        '<stop offset="1" stop-color="#([0-9a-f]{6})"/></linearGradient>',
      );
      return (top: int.parse(found[1]!, radix: 16), bottom: int.parse(found[2]!, radix: 16));
    }

    final isCut = svg.contains('<mask');
    final size = double.parse(take(r'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 (\d+) \1">')[1]!);
    final side = _number(size);
    take('<rect width="$side" height="$side" fill="${isCut ? '#fff' : r'url\(#sky\)'}"/>');
    final circle = take(
      r'<circle cx="(\d+)" cy="(\d+)" r="(\d+)" fill="url\(#sun\)"'
      '${isCut ? r' mask="url\(#cut\)"' : ''}/>',
    );
    final centre = Point(double.parse(circle[1]!), double.parse(circle[2]!));
    final radius = double.parse(circle[3]!);
    final group = take('<g fill="#([0-9a-f]+)">');
    final path = take('<path fill-rule="evenodd"${isCut ? '()' : ' fill="#([0-9a-f]{6})"'} d="([^"]+)"/>');
    final house = _rings(path[2]!);
    final stripes = <Rectangle<double>>[];
    final stripe = RegExp(r'<rect x="(\d+)" y="(\d+)" width="(\d+)" height="(\d+)"/>');
    for (final found in stripe.allMatches(rest)) {
      final [x, y, width, height] = [for (var i = 1; i <= 4; i++) double.parse(found[i]!)];
      stripes.add(Rectangle(x, y, width, height));
    }
    final artwork = Artwork._(
      size: size,
      sky: isCut ? null : fade('sky'),
      sun: fade('sun'),
      centre: centre,
      radius: radius,
      stripes: stripes,
      stripeColour: isCut ? null : int.parse(group[1]!, radix: 16),
      house: house,
      houseColour: isCut ? null : int.parse(path[1]!, radix: 16),
    );

    rest = rest.replaceAll(stripe, '').replaceAll(RegExp(r'<!--.*?-->|</?defs>|</g>|</svg>|\s'), '');
    if (isCut) rest = rest.replaceFirst('<maskid="cut">', '').replaceFirst('</mask>', '');
    if (rest.isNotEmpty) refuse('unknown: $rest');
    for (var i = 1; i < stripes.length; i++) {
      if (stripes[i].top < stripes[i - 1].bottom) refuse('the stripes must go from top to bottom');
    }
    if (house.any((ring) => ring.any((point) => point.distanceTo(centre) > radius))) {
      refuse('the house must lie inside the sun');
    }
    return artwork;
  }

  final double size;

  /// Null in a file where the stripes and the house are holes in the sun; so are the two other colours.
  final Fade? sky;
  final Fade sun;
  final Point<double> centre;
  final double radius;
  final List<Rectangle<double>> stripes;
  final int? stripeColour;

  /// The outline of the house, then its door.
  final List<Ring> house;
  final int? houseColour;

  double get _sunTop => centre.y - radius;
  double get _sunBottom => centre.y + radius;

  double _halfWidth(double y) => sqrt(max(0, radius * radius - (y - centre.y) * (y - centre.y)));

  List<double> _sunSpans(double y) {
    final half = _halfWidth(y);
    return half == 0 ? const [] : [centre.x - half, centre.x + half];
  }

  List<double> _houseSpans(double y) {
    final places = <double>[];
    for (final ring in house) {
      for (var i = 0; i < ring.length; i++) {
        final a = ring[i], b = ring[(i + 1) % ring.length];
        if ((a.y <= y) != (b.y <= y)) places.add(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x));
      }
    }
    return places..sort();
  }

  /// The house lies inside the sun, so its places turn the sun off and on again.
  List<double> _cutSunSpans(double y) => stripes.any((stripe) => y >= stripe.top && y < stripe.bottom)
      ? const []
      : ([..._sunSpans(y), ..._houseSpans(y)]..sort());

  /// The shapes from back to front. A fade runs from the first number to the second.
  List<(_Spans, Fade, double, double)> get _layers {
    if (sky == null) return [(_cutSunSpans, sun, _sunTop, _sunBottom)];
    Fade plain(int colour) => (top: colour, bottom: colour);
    return [
      ((_) => [0, size], sky!, 0, size),
      (_sunSpans, sun, _sunTop, _sunBottom),
      for (final stripe in stripes)
        (
          (y) => y >= stripe.top && y < stripe.bottom ? [stripe.left, stripe.right] : const [],
          plain(stripeColour!),
          0,
          size,
        ),
      (_houseSpans, plain(houseColour!), 0, size),
    ];
  }

  /// The cut sun as the path of an Android vector, with the rule "evenOdd". Android has no mask, and its clip paths
  /// have rough edges, so each band between two stripes is a shape of its own.
  String get _cutSunPath {
    final path = StringBuffer();
    var top = _sunTop;
    for (final (:start, :end) in [
      for (final stripe in stripes) (start: stripe.top, end: stripe.bottom),
      (start: _sunBottom, end: _sunBottom),
    ]) {
      final upper = _halfWidth(top), lower = _halfWidth(start), r = _number(radius);
      path
        ..write('M${_number(centre.x - upper)},${_number(top)}H${_number(centre.x + upper)}')
        ..write('A$r,$r 0,0 1 ${_number(centre.x + lower)},${_number(start)}H${_number(centre.x - lower)}')
        ..write('A$r,$r 0,0 1 ${_number(centre.x - upper)},${_number(top)}z');
      for (final ring in house) {
        final part = _above(_above(ring, start, 1), top, -1);
        if (part.isEmpty) continue;
        path
          ..write('M')
          ..write(part.map((point) => '${_number(point.x)},${_number(point.y)}').join('L'))
          ..write('z');
      }
      top = end;
    }
    return '$path';
  }
}

/// The part of [ring] above the horizontal line at [y] when [side] is 1, or below it when [side] is -1.
Ring _above(Ring ring, double y, int side) {
  final part = <Point<double>>[];
  for (var i = 0; i < ring.length; i++) {
    final a = ring[i], b = ring[(i + 1) % ring.length];
    final isIn = side * (y - a.y) >= 0;
    if (isIn) part.add(a);
    if (isIn != side * (y - b.y) >= 0) part.add(Point(a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x), y));
  }
  return part;
}

/// The rings of a path of straight lines: M, L, H, V and Z.
List<Ring> _rings(String path) {
  if (RegExp(r'[^MLHVZ\d. ]').hasMatch(path)) throw FormatException('only M, L, H, V and Z are known', path);
  final rings = <Ring>[];
  for (final step in RegExp(r'([MLHVZ])([\d. ]*)').allMatches(path)) {
    final to = [
      for (final number in step[2]!.trim().split(' '))
        if (number.isNotEmpty) double.parse(number),
    ];
    final wanted = switch (step[1]) {
      'Z' => 0,
      'H' || 'V' => 1,
      _ => 2,
    };
    if (to.length != wanted) throw FormatException('${step[1]} takes $wanted numbers', path);
    switch (step[1]) {
      case 'M':
        rings.add([Point(to[0], to[1])]);
      case 'L':
        rings.last.add(Point(to[0], to[1]));
      case 'H':
        rings.last.add(Point(to[0], rings.last.last.y));
      case 'V':
        rings.last.add(Point(rings.last.last.x, to[0]));
    }
  }
  return rings;
}

Artwork _read(String name) => Artwork.parse(name, File('$_sources/$name').readAsStringSync());

void main() {
  for (final MapEntry(key: path, value: bytes) in makeIcons().entries) {
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
  }
}

/// Every file this script makes: its path in app/, and its bytes.
Map<String, List<int>> makeIcons() {
  final icon = _read('icon.svg');
  final foreground = _read('icon-foreground.svg');
  final tinted = _read('icon-tinted.svg');
  return {
    // Xcode makes the other sizes. iOS cuts the corners and refuses transparency in the first; it puts its own
    // background behind the dark one, and reads the tinted one as shades of grey on black.
    '$_ios/AppIcon.appiconset/AppIcon.png': _draw(icon, 1024, _Pixels.rgb),
    '$_ios/AppIcon.appiconset/AppIcon-Dark.png': _draw(foreground, 1024, _Pixels.rgba),
    '$_ios/AppIcon.appiconset/AppIcon-Tinted.png': _draw(tinted, 1024, _Pixels.grey),
    for (final (scale, suffix) in [(1, ''), (2, '@2x'), (3, '@3x')])
      '$_ios/LaunchImage.imageset/LaunchImage$suffix.png': _draw(foreground, _launchSize * scale, _Pixels.rgba),

    // The icon of Android 7, which nothing cuts.
    for (final (density, size) in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)])
      '$_android/mipmap-$density/ic_launcher.png': _draw(icon, size, _Pixels.rgba, rounded: true),
    '$_android/drawable/ic_launcher_background.xml': utf8.encode(_fadeShape(icon.sky!)),
    '$_android/drawable/ic_launcher_foreground.xml': utf8.encode(_adaptiveLayer(foreground)),
    '$_android/drawable/ic_launcher_monochrome.xml': utf8.encode(_adaptiveLayer(tinted)),
    // Android draws the shape alone, in one colour.
    '$_android/drawable/ic_notification.xml': utf8.encode(
      _vector(tinted, dp: 24, view: tinted.size, scale: 1, x: 0, y: 0),
    ),
    '$_android/drawable/launch_icon.xml': utf8.encode(
      _vector(foreground, dp: _launchSize, view: foreground.size, scale: 1, x: 0, y: 0),
    ),

    '$_web/icon.svg': File('$_sources/icon.svg').readAsBytesSync(),
    '$_web/favicon.svg': File('$_sources/icon-favicon.svg').readAsBytesSync(),
    '$_web/icon-192.png': _draw(icon, 192, _Pixels.rgb),
    '$_web/icon-512.png': _draw(icon, 512, _Pixels.rgb),
    // The sun lies inside the circle that every mask leaves: 80% of the width.
    '$_web/icon-maskable-512.png': _draw(icon, 512, _Pixels.rgb),
  };
}

/// The colour types of a PNG file. [rgb] and [grey] have no transparency: what is empty is black.
enum _Pixels {
  grey(type: 0, channels: 1),
  rgb(type: 2, channels: 3),
  rgba(type: 6, channels: 4);

  const _Pixels({required this.type, required this.channels});

  final int type;
  final int channels;
}

/// A PNG file of [width] by [width] pixels.
Uint8List _draw(Artwork art, int width, _Pixels pixels, {bool rounded = false}) {
  final raw = BytesBuilder();
  for (var y = 0; y < width; y++) {
    final colours = Float64List(width * 3); // each multiplied by its opacity
    final opacities = Float64List(width);
    for (final (spans, fade, from, to) in art._layers) {
      final cover = _cover(spans, y, width, art.size);
      final place = (((y + 0.5) * art.size / width - from) / (to - from)).clamp(0.0, 1.0);
      for (var x = 0; x < width; x++) {
        final share = cover[x];
        if (share == 0) continue;
        for (var channel = 0; channel < 3; channel++) {
          final top = _channel(fade.top, channel), bottom = _channel(fade.bottom, channel);
          final at = x * 3 + channel;
          colours[at] = colours[at] * (1 - share) + (top + (bottom - top) * place) * share;
        }
        opacities[x] = opacities[x] * (1 - share) + share;
      }
    }
    final corners = rounded ? _cover(_roundedSquare(art.size), y, width, art.size) : null;
    final row = Uint8List(1 + width * pixels.channels); // the first byte names the filter: none
    for (var x = 0; x < width; x++) {
      final opacity = opacities[x];
      for (var channel = 0; channel < min(3, pixels.channels); channel++) {
        final colour = colours[x * 3 + channel];
        final value = pixels == _Pixels.rgba && opacity > 0 ? colour / opacity : colour;
        row[1 + x * pixels.channels + channel] = value.round();
      }
      if (pixels == _Pixels.rgba) row[1 + x * 4 + 3] = (255 * opacity * (corners?[x] ?? 1)).round();
    }
    raw.add(row);
  }
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, width)
    ..setUint8(8, 8) // bits
    ..setUint8(9, pixels.type);
  return (BytesBuilder()
        ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        ..add(_chunk('IHDR', Uint8List.sublistView(header)))
        ..add(_chunk('IDAT', zlib.encode(raw.takeBytes())))
        ..add(_chunk('IEND', const [])))
      .takeBytes();
}

/// How much of each pixel of row [y] the shape covers, from 0 to 1.
Float64List _cover(_Spans spans, int y, int width, double size) {
  const lines = 16; // in each row, for smooth edges
  final cover = Float64List(width);
  for (var line = 0; line < lines; line++) {
    final places = spans((y + (line + 0.5) / lines) * size / width);
    for (var i = 0; i < places.length; i += 2) {
      final start = places[i] * width / size, end = places[i + 1] * width / size;
      for (var x = max(0, start.floor()); x < min(width, end.ceil()); x++) {
        cover[x] += (min(end, x + 1) - max(start, x)) / lines;
      }
    }
  }
  return cover;
}

_Spans _roundedSquare(double size) => (y) {
  final radius = size * _cornerRadius;
  final into = max(0, max(radius - y, y - (size - radius))); // how far the line is into the corners
  final side = radius - sqrt(radius * radius - into * into);
  return [side, size - side];
};

int _channel(int colour, int channel) => colour >> (16 - channel * 8) & 0xFF;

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

String _number(double value) => value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

String _hex(int colour) => '#${colour.toRadixString(16).padLeft(6, '0')}';

const _made = '<?xml version="1.0" encoding="utf-8"?>\n<!-- Made by tool/icons.dart. -->\n';

String _fadeShape(Fade fade) =>
    '''
$_made<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <gradient android:angle="270" android:startColor="${_hex(fade.top)}" android:endColor="${_hex(fade.bottom)}" />
</shape>
''';

/// A layer of the adaptive icon: 108 dp wide, with the middle of the sun in its middle.
String _adaptiveLayer(Artwork art) {
  final scale = _adaptiveSun / (2 * art.radius);
  return _vector(art, dp: 108, view: 108, scale: scale, x: 54 - art.centre.x * scale, y: 54 - art.centre.y * scale);
}

String _vector(
  Artwork art, {
  required int dp,
  required double view,
  required double scale,
  required double x,
  required double y,
}) =>
    '''
$_made<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="${dp}dp"
    android:height="${dp}dp"
    android:viewportWidth="${_number(view)}"
    android:viewportHeight="${_number(view)}">
    <group
        android:scaleX="${scale.toStringAsFixed(6)}"
        android:scaleY="${scale.toStringAsFixed(6)}"
        android:translateX="${_number(x)}"
        android:translateY="${_number(y)}">
        <path
            android:fillType="evenOdd"
            android:pathData="${art._cutSunPath}">
            <aapt:attr name="android:fillColor">
                <gradient
                    android:type="linear"
                    android:startX="${_number(art.centre.x)}"
                    android:startY="${_number(art._sunTop)}"
                    android:endX="${_number(art.centre.x)}"
                    android:endY="${_number(art._sunBottom)}"
                    android:startColor="${_hex(art.sun.top)}"
                    android:endColor="${_hex(art.sun.bottom)}" />
            </aapt:attr>
        </path>
    </group>
</vector>
''';
