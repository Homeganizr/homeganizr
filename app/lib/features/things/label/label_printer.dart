import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'label_printer_other.dart' if (dart.library.js_interop) 'label_printer_web.dart' as device;

part 'label_printer.g.dart';

/// What takes the finished label.
abstract interface class LabelPrinter {
  /// Opens the print dialog. A browser that cannot print a file from inside a page saves it instead.
  Future<void> print(Uint8List pdf, {required String fileName});

  void save(Uint8List pdf, {required String fileName});

  /// Takes the last label out of the page. The screen of the label calls it as it goes.
  void forget();
}

@Riverpod(keepAlive: true)
LabelPrinter labelPrinter(Ref ref) => device.createLabelPrinter();
