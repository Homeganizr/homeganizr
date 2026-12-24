import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/report_error.dart';

void main() {
  test('an error is named by its kind, never by its text', () {
    final lines = <String>[];
    final before = debugPrint;
    debugPrint = (line, {wrapWidth}) => lines.add('$line');
    addTearDown(() => debugPrint = before);
    reportError(const FormatException('typed words'), 'query');
    reportError(FlutterError('A row is too wide.\nmore words'), 'layout');
    expect(lines, ['[query] FormatException', '[layout] A row is too wide.']);
  });
}
