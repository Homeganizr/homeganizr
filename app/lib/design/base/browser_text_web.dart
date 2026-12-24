import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';

@JS('window.addEventListener')
external void _listen(String type, JSFunction listener, bool capture);

@JS('document.activeElement')
external _Element? get _active;

extension type _Event._(JSObject _) implements JSObject {
  external JSObject? get target;
  external _Element? get relatedTarget;
  external void stopImmediatePropagation();
}

extension type _Element._(JSObject _) implements JSObject {
  external String? get tagName;
  external void focus(_FocusOptions options);
}

extension type _FocusOptions._(JSObject _) implements JSObject {
  external factory _FocusOptions({bool preventScroll});
}

@JS('document.querySelectorAll')
external _Inputs _findAll(String selector);

@JS('document.body')
external JSObject get _body;

@JS('CSS.escape')
external String _escape(String text);

@JS('MutationObserver')
extension type _Observer._(JSObject _) implements JSObject {
  external _Observer(JSFunction changed);
  external void observe(JSObject target, _What what);
  external void disconnect();
}

extension type _What._(JSObject _) implements JSObject {
  external factory _What({bool childList, bool subtree});
}

extension type _Inputs._(JSObject _) implements JSObject {
  external int get length;
  external _Input item(int index);
}

extension type _Input._(JSObject _) implements _Element {
  external bool get isConnected;
  external String get value;
  external set value(String text);
  external bool get readOnly;
  external set readOnly(bool readOnly);
}

/// Tells the browser's own `<input>` of a text field what a screen reader has to know. Flutter's web engine tells it only
/// while the field has the focus: at any other time the input is empty, and it is read-only or not as it was then.
///
/// It also keeps the browser's focus in the field that has the app's. See [_keepFocus].
class BrowserText {
  BrowserText({
    required this.id,
    required this.controller,
    required this.node,
    required this.writes,
    required this._readOnly,
  }) {
    _start();
    _all.add(this);
    controller.addListener(_sync);
    node.addListener(_sync);
    // The engine makes the input after the first frame, and a new one when a dialog has covered the page.
    _observer ??= _Observer(
      ((JSObject _, JSObject _) {
        for (final field in [..._all]) {
          if (!field._isThere) field._sync();
        }
      }).toJS,
    )..observe(_body, _What(childList: true, subtree: true));
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  static final _all = <BrowserText>[];
  static _Observer? _observer;

  /// The identifier of the field in the semantics tree.
  final String id;
  final TextEditingController controller;
  final FocusNode node;

  /// Whether the text goes in too. False for a field whose text `BrowserField` looks after.
  final bool writes;

  bool _readOnly;
  set readOnly(bool readOnly) {
    if (_readOnly == readOnly) return;
    _readOnly = readOnly;
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  _Input? _own;
  bool get _isThere => _own?.isConnected ?? false;

  _Input? get _input {
    if (_isThere) return _own;
    // While one screen takes the place of another, the page can hold two inputs of this name.
    final found = _findAll('[flt-semantics-identifier="${_escape(id)}"] :is(input, textarea)');
    for (var i = 0; i < found.length; i++) {
      final input = found.item(i);
      if (!_all.any((field) => field != this && field._own == input)) return _own = input;
    }
    return _own = null;
  }

  void _sync() {
    if (!_all.contains(this)) return;
    final input = _input;
    if (input == null) return;
    if (input.readOnly != _readOnly) input.readOnly = _readOnly;
    // The engine writes to the field that has the focus.
    if (writes && !node.hasFocus && input.value != controller.text) input.value = controller.text;
  }

  static bool _listening = false;

  /// A pointer goes down just now. It may take the focus from a field.
  static bool _pressing = false;

  static void _start() {
    if (_listening) return;
    _listening = true;
    _listen(
      'mousedown',
      ((JSObject _) {
        _pressing = true;
        Timer.run(() => _pressing = false);
      }).toJS,
      true,
    );
    // After a quick tap this comes first: the timer waits until the next frame is drawn.
    _listen('mouseup', ((JSObject _) => _pressing = false).toJS, true);
    _listen('blur', _keepFocus.toJS, true);
  }

  /// When a field closes its text connection, the web engine gives the browser's focus to the page, one turn later. It
  /// does not look whether the field has opened a new connection meanwhile, as when it lost the focus and got it back:
  /// the ring would stand around the field, and what is typed would go nowhere. The engine does not hear of that loss,
  /// so its connection stays open, and the field gets the browser's focus back.
  static void _keepFocus(_Event event) {
    if (_pressing || event.relatedTarget?.tagName != 'FLUTTER-VIEW') return;
    for (final field in _all) {
      final input = field._own;
      if (input != event.target || !field.node.hasFocus) continue;
      event.stopImmediatePropagation();
      scheduleMicrotask(() {
        if (_active?.tagName == 'FLUTTER-VIEW' && field.node.hasFocus && input!.isConnected) {
          input.focus(_FocusOptions(preventScroll: true));
        }
      });
      return;
    }
  }

  void dispose() {
    _all.remove(this);
    controller.removeListener(_sync);
    node.removeListener(_sync);
    // Nothing that was typed stays in the page. The engine looks after a field that keeps the focus.
    if (writes && !node.hasFocus) _own?.value = '';
    _own = null;
    if (_all.isNotEmpty) return;
    _observer?.disconnect();
    _observer = null;
  }
}
