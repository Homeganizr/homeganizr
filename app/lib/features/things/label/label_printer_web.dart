import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:web/web.dart' as web;

import 'label_printer.dart';

LabelPrinter createLabelPrinter() => _Browser();

/// The package `printing` does the same, but runs its script through `eval` and can fetch another one from a public
/// server.
class _Browser implements LabelPrinter {
  web.HTMLIFrameElement? _frame;
  String? _printed;

  static String _address(Uint8List pdf) =>
      web.URL.createObjectURL(web.Blob([pdf.toJS].toJS, web.BlobPropertyBag(type: 'application/pdf')));

  /// On a phone only Safari itself prints a file inside a page. The others print the page around it, or nothing.
  static bool get _printsInside {
    final agent = web.window.navigator.userAgent;
    if (!web.window.navigator.pdfViewerEnabled) return false;
    if (!agent.contains('Mobile') && !agent.contains('Android')) return true;
    return RegExp(r'\((iPhone|iPad|iPod)[^)]*\).* Version/[\d.]+ Mobile/\w+ Safari/[\d.]+$').hasMatch(agent);
  }

  @override
  Future<void> print(Uint8List pdf, {required String fileName}) async {
    if (!_printsInside) return save(pdf, fileName: fileName);
    // The last label stays until the next one, or until the screen goes: nobody tells when the print dialog has closed.
    forget();
    final address = _printed = _address(pdf);
    final frame = _frame = web.HTMLIFrameElement()
      ..tabIndex = -1
      // Firefox prints only what is laid out, so it is there, and nobody sees it.
      ..style.cssText = 'position:fixed;left:0;top:0;width:1px;height:100px;border:0;opacity:0;pointer-events:none';
    frame.setAttribute('aria-hidden', 'true');
    final ready = Completer<void>();
    frame.addEventListener('load', ((web.Event _) => ready.isCompleted ? null : ready.complete()).toJS);
    frame.src = address;
    web.document.body!.append(frame);
    await ready.future.timeout(const Duration(seconds: 20));
    // Safari says "loaded" before its viewer is ready.
    if (!web.window.navigator.userAgent.contains('Chrome')) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    // The screen has gone meanwhile.
    if (frame != _frame) return;
    final focused = web.document.activeElement;
    frame.contentWindow!
      ..focus()
      ..print();
    if (focused.isA<web.HTMLElement>()) (focused! as web.HTMLElement).focus(web.FocusOptions(preventScroll: true));
  }

  @override
  void forget() {
    _frame?.remove();
    if (_printed case final printed?) web.URL.revokeObjectURL(printed);
    _frame = _printed = null;
  }

  @override
  bool get shares => false;

  @override
  Future<void> save(Uint8List pdf, {required String fileName, Rect? from}) async {
    final address = _address(pdf);
    final link = web.HTMLAnchorElement()
      ..href = address
      ..download = fileName;
    web.document.body!.append(link);
    link
      ..click()
      ..remove();
    // The browser has started to read it by then.
    Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(address));
  }
}
