import 'package:flutter/widgets.dart';
import 'package:qr/qr.dart';

import '../../../core/api/api.dart';
import '../../../design/design.dart';

/// The address of a place's own screen, which its label holds: the app's own address, as this browser knows it, and the
/// id of the place. The React app prints the same, so an old label opens the same screen.
String labelAddress(String placeId, {String? origin}) => '${origin ?? apiOrigin}/things/$placeId';

/// The QR code of a text, made on the device: nothing is fetched, and nobody else sees the text.
class LabelCode {
  LabelCode(String text) : _code = QrImage(QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M));

  final QrImage _code;

  /// The light border that the standard asks for, in modules, so that a scanner finds the code.
  static const quietZone = 4;

  /// The number of modules of a side, with the quiet zone.
  int get size => _code.moduleCount + 2 * quietZone;

  /// The dark modules, as squares of one unit, from the top left.
  Iterable<Offset> get dark sync* {
    for (var y = 0; y < _code.moduleCount; y++) {
      for (var x = 0; x < _code.moduleCount; x++) {
        if (_code.isDark(y, x)) yield Offset((x + quietZone).toDouble(), (y + quietZone).toDouble());
      }
    }
  }
}

/// The code on the screen, dark on white in every theme.
class LabelCodeView extends StatelessWidget {
  const LabelCodeView(this.code, {super.key, required this.label});

  final LabelCode code;

  /// What a screen reader says.
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    identifier: 'image.code',
    image: true,
    label: label,
    child: AspectRatio(aspectRatio: 1, child: CustomPaint(painter: _CodePainter(code, context.colors.textOnLabel))),
  );
}

class _CodePainter extends CustomPainter {
  const _CodePainter(this.code, this.color);

  final LabelCode code;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // One path without soft edges: two squares side by side would show a light line between them.
    final squares = Path();
    for (final at in code.dark) {
      squares.addRect(at & const Size.square(1));
    }
    canvas
      ..scale(size.width / code.size)
      ..drawPath(
        squares,
        Paint()
          ..color = color
          ..isAntiAlias = false,
      );
  }

  @override
  bool shouldRepaint(_CodePainter old) => old.code != code || old.color != color;
}
