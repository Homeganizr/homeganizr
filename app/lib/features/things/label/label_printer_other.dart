import 'dart:typed_data';

import 'label_printer.dart';

LabelPrinter createLabelPrinter() => const _OtherPrinter();

/// The phone apps bring the print sheet of the phone. Until then the label says that it could not be made.
class _OtherPrinter implements LabelPrinter {
  const _OtherPrinter();

  @override
  Future<void> print(Uint8List pdf, {required String fileName}) => throw UnsupportedError('no printer');

  @override
  void save(Uint8List pdf, {required String fileName}) => throw UnsupportedError('no files');

  @override
  void forget() {}
}
