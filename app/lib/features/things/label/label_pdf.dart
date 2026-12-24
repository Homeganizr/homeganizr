/// The label as a file to print. The screen loads this library when it needs it, because it is large.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
// The package does not export the type of the catalogue's own entries.
import 'package:pdf/src/pdf/format/dict.dart' show PdfDict; // ignore: implementation_imports
import 'package:pdf/widgets.dart' as pw;

import '../../../design/design.dart';
import 'label_code.dart';

const _mm = PdfPageFormat.mm;
const _padding = 3.3 * _mm;

/// A width that suits a common sticker, or a piece of paper cut out around it.
const labelWidth = 62 * _mm;
const _wordsWidth = labelWidth - 2 * _padding;

/// One page, as large as the label, with nothing else on it. [type] and [colors] are the app's own.
///
/// The words are set in the app's fonts, which are in the file. When a name has a character that these fonts do not
/// have, or a word longer than the label is wide, Flutter draws it instead, as it does on the screen, and the file
/// holds that drawing. A character that shows as a box on the screen is a box on the label too.
Future<Uint8List> labelPdf({
  required LabelCode code,
  required String name,
  required String path,
  required ArcadeType type,
  required ArcadeColors colors,
}) async {
  final ink = PdfColor.fromInt(colors.textOnLabel.toARGB32());
  final paper = PdfColor.fromInt(colors.surfaceLabel.toARGB32());
  final display = await _font('bungee-latin-400-normal');
  final body = await _font('atkinson-hyperlegible-latin-400-normal');
  final ext = await _font('atkinson-hyperlegible-latin-ext-400-normal');
  final document = pw.Document(title: name);
  // A viewer may otherwise blow the label up to the size of the paper.
  document.document.catalog.params['/ViewerPreferences'] = PdfDict.values({'/PrintScaling': const PdfName('/None')});

  Future<pw.Widget> words(String text, List<ByteData> fonts, TextStyle style) async {
    if (_canSet(text, fonts, style)) {
      return pw.Text(
        text,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          font: pw.Font.ttf(fonts.first),
          fontFallback: [for (final font in fonts.skip(1)) pw.Font.ttf(font)],
          fontSize: style.fontSize,
          color: ink,
        ),
      );
    }
    return _drawn(document.document, text, style, colors.surfaceLabel);
  }

  final nameWords = await words(name, [display, body, ext], type.display(14, height: 1.15, color: colors.textOnLabel));
  final pathWords = await words(path, [body, ext], type.text(9, height: 1.3, color: colors.textOnLabel));
  document.addPage(
    pw.Page(
      pageFormat: const PdfPageFormat(labelWidth, double.infinity),
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Container(
        width: labelWidth,
        padding: const pw.EdgeInsets.all(_padding),
        decoration: pw.BoxDecoration(
          color: paper,
          border: pw.Border.all(color: ink, width: 0.3 * _mm),
        ),
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.SizedBox.square(
              dimension: 46 * _mm,
              child: pw.CustomPaint(painter: (canvas, size) => _drawCode(canvas, size, code, ink)),
            ),
            pw.SizedBox(height: 2 * _mm),
            nameWords,
            pw.SizedBox(height: 2 * _mm),
            pathWords,
          ],
        ),
      ),
    ),
  );
  return document.save();
}

Future<ByteData> _font(String file) => rootBundle.load('assets/fonts/$file.ttf');

void _drawCode(PdfGraphics canvas, PdfPoint size, LabelCode code, PdfColor ink) {
  final module = size.x / code.size;
  canvas.setFillColor(ink);
  for (final at in code.dark) {
    // The origin of a page is at the bottom left.
    canvas.drawRect(at.dx * module, size.y - (at.dy + 1) * module, module, module);
  }
  canvas.fillPath();
}

/// Whether [fonts] have every character of [text], and each word fits.
bool _canSet(String text, List<ByteData> fonts, TextStyle style) {
  final known = {for (final font in fonts) ...TtfParser(font).charToGlyphIndexMap.keys};
  if (!text.runes.every((rune) => rune == 0x20 || known.contains(rune))) return false;
  final painter = _painter(text, style);
  final fits = painter.minIntrinsicWidth <= _wordsWidth;
  painter.dispose();
  return fits;
}

TextPainter _painter(String text, TextStyle style) => TextPainter(
  text: TextSpan(text: text, style: style),
  textAlign: TextAlign.center,
  textDirection: TextDirection.ltr,
)..layout(maxWidth: _wordsWidth);

Future<pw.Widget> _drawn(PdfDocument document, String text, TextStyle style, Color paper) async {
  final (:dots, :width, :height) = await drawWords(text, style, paper);
  final drawing = PdfImage(document, image: dots, width: width, height: height, alpha: false);
  return pw.Image(pw.ImageProxy(drawing), width: _wordsWidth, height: _wordsWidth * height / width);
}

/// The words as a drawing as wide as the label's words, with 600 dots for each inch and three bytes for each dot.
@visibleForTesting
Future<({Uint8List dots, int width, int height})> drawWords(String text, TextStyle style, Color paper) async {
  const scale = 600 / 72;
  final painter = _painter(text, style);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(scale)
    ..drawColor(paper, BlendMode.src);
  painter.paint(canvas, Offset((_wordsWidth - painter.width) / 2, 0));
  final (width, height) = ((_wordsWidth * scale).ceil(), (painter.height * scale).ceil());
  painter.dispose();
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  final rgba = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  final dots = Uint8List(width * height * 3);
  for (var i = 0; i < width * height; i++) {
    dots
      ..[i * 3] = rgba[i * 4]
      ..[i * 3 + 1] = rgba[i * 4 + 1]
      ..[i * 3 + 2] = rgba[i * 4 + 2];
  }
  return (dots: dots, width: width, height: height);
}
