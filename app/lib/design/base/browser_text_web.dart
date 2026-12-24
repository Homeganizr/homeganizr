import 'dart:js_interop';

import 'package:flutter/widgets.dart';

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

extension type _Input._(JSObject _) implements JSObject {
  external bool get isConnected;
  external String get value;
  external set value(String text);
  external bool get readOnly;
  external set readOnly(bool readOnly);
}

/// Tells the browser's own `<input>` of a text field what a screen reader has to know. Flutter's web engine tells it only
/// while the field has the focus: at any other time the input is empty, and it is read-only or not as it was then.
class BrowserText {
  BrowserText({
    required this.id,
    required this.controller,
    required this.node,
    required this.writes,
    required this._readOnly,
  }) {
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
