import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:printing/printing.dart';

import '../left_files_other.dart';
import 'label_printer.dart';

LabelPrinter createLabelPrinter() => PhonePrinter();

/// The print sheet and the share sheet of a phone, through `printing`.
class PhonePrinter implements LabelPrinter {
  PhonePrinter({Directory? folder, this.keep = const Duration(minutes: 10)}) : _folder = folder ?? packageFolder;

  final Directory _folder;

  /// How long a shared label stays. Neither system tells when the other app has read it.
  final Duration keep;
  Timer? _deleting;

  @override
  bool get shares => true;

  /// It is done when the print sheet has the label. What follows is between the member and the printer: Android would
  /// tell only when the printer has finished, or after ten minutes.
  @override
  Future<void> print(Uint8List pdf, {required String fileName}) {
    final handedOn = Completer<void>();
    void done([Object? _]) => handedOn.isCompleted ? null : handedOn.complete();
    void failed(Object error, StackTrace trace) => handedOn.isCompleted ? null : handedOn.completeError(error, trace);
    unawaited(
      Printing.layoutPdf(
        name: fileName,
        // The label has its own size, whatever the paper.
        dynamicLayout: false,
        onLayout: (_) {
          done();
          return pdf;
        },
      ).then(done, onError: failed),
    );
    return handedOn.future;
  }

  @override
  Future<void> save(Uint8List pdf, {required String fileName, required Rect from}) async {
    _deleting?.cancel();
    await deleteFiles(_folder, labelFiles);
    // When the app ends before that, the file goes at the next start.
    _deleting = Timer(keep, () => unawaited(deleteFiles(_folder, labelFiles)));
    await Printing.sharePdf(bytes: pdf, filename: _short(fileName), bounds: from);
  }

  /// A file name has room for 255 bytes, and the package says nothing when that is too few.
  static String _short(String fileName) {
    final name = fileName.replaceFirst(RegExp(r'\.pdf$'), '').runes.take(50);
    return '${String.fromCharCodes(name).trim()}.pdf';
  }

  /// The screen can go while the other app still reads the file: [keep] ends it.
  @override
  void forget() {}
}
