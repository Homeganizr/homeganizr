import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/things/label/label_printer_other.dart';

void main() {
  const channel = MethodChannel('net.nfet.printing');
  final pdf = Uint8List.fromList('%PDF'.codeUnits);
  late Directory folder;
  late PhonePrinter printer;
  final calls = <MethodCall>[];

  setUp(() {
    folder = Directory.systemTemp.createTempSync('labels');
    printer = PhonePrinter(folder: folder);
    calls.clear();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  /// The system answers a call of the package with [answer].
  void system(Object? Function(MethodCall call) answer) {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return answer(call);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Future<void> tell(String method, Map<String, Object?> arguments) => TestWidgetsFlutterBinding
      .instance
      .defaultBinaryMessenger
      .handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall(method, arguments)), (_) {});

  testWidgets('"Share" opens the share sheet at the key, and deletes the label before', (tester) async {
    system((_) => 1);
    await tester.runAsync(() async {
      File('${folder.path}/Attic.pdf').writeAsBytesSync(pdf);
      await printer.save(pdf, fileName: '${'é' * 200}.pdf', from: const Rect.fromLTWH(10, 20, 30, 40));
    });
    expect(folder.listSync(), isEmpty);
    final sent = calls.single.arguments as Map;
    expect(calls.single.method, 'sharePdf');
    expect(sent['doc'], pdf);
    expect(sent['name'], '${'é' * 50}.pdf');
    expect([sent['x'], sent['y'], sent['w'], sent['h']], [10, 20, 30, 40]);
  });

  test('a shared label is deleted after a while', () async {
    system((_) => 1);
    printer = PhonePrinter(folder: folder, keep: const Duration(milliseconds: 100));
    await printer.save(pdf, fileName: 'Attic.pdf', from: Rect.zero);
    // As the package does.
    File('${folder.path}/Attic.pdf').writeAsBytesSync(pdf);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(folder.listSync(), isEmpty);
  });

  testWidgets('"Print" is done when the print sheet has the label', (tester) async {
    system((_) => 1);
    var done = false;
    final printing = printer.print(pdf, fileName: 'Attic.pdf').then((_) => done = true);
    await tester.pump();
    final sent = calls.single.arguments as Map;
    expect(calls.single.method, 'printPdf');
    expect(sent['name'], 'Attic.pdf');
    expect(sent['dynamic'], isFalse);
    expect(done, isFalse);
    await tell('onLayout', {
      'job': sent['job'],
      'width': 595.0,
      'height': 842.0,
      'marginLeft': 0.0,
      'marginTop': 0.0,
      'marginRight': 0.0,
      'marginBottom': 0.0,
    });
    await printing;
    // A printer that fails later is not the label's fault.
    await tell('onCompleted', {'job': sent['job'], 'completed': false, 'error': 'no paper'});
    await tester.pump();
  });

  testWidgets('a device that cannot print says so', (tester) async {
    system((_) => 1);
    final printing = expectLater(printer.print(pdf, fileName: 'Attic.pdf'), throwsA(anything));
    await tester.pump();
    final job = (calls.single.arguments as Map)['job'];
    await tell('onCompleted', {'job': job, 'completed': false, 'error': 'Printing not available'});
    await printing;
  });
}
