import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/widgets.dart';

@JS('window.addEventListener')
external void _listen(String type, JSFunction listener, bool capture);

@JS('document.querySelectorAll')
external _Inputs _findAll(String selector);

@JS('document.activeElement')
external JSObject? get _active;

@JS('CSS.escape')
external String _escape(String text);

extension type _Event._(JSObject _) implements JSObject {
  external JSObject? get target;
  external void stopImmediatePropagation();
}

extension type _Inputs._(JSObject _) implements JSObject {
  external int get length;
  external _Input item(int index);
}

extension type _Input._(JSObject _) implements JSObject {
  external bool get isConnected;
  external String get value;
  external set value(String text);
  external String? get name;
  external set name(String name);
  external set autocomplete(String kind);
  external void remove();
}

/// The names of the engine's `BrowserAutofillHints`, for the fields of this app.
const _kinds = {AutofillHints.password: 'current-password', AutofillHints.newPassword: 'new-password'};

const _forms = 'form[id^="flt-af-"]';

/// Keeps a text field and the browser's own `<input>` of it the same, so that a password manager can fill the field.
///
/// While the semantics tree is on, Flutter's web engine lays a real `<input>` over each text field from the start. It
/// listens to that input only while the field has the focus, and three things then lose what a manager fills in:
///
/// - Chromium fills an input between a `focus` and a `blur` event that it makes itself, without moving the focus. The
///   engine takes the event for a real one, gives the focus to the field, and writes the field's empty text over the
///   password that has just been filled in.
/// - An input without the focus is filled without a word to the app.
/// - When a field of an `AutofillGroup` has the focus, the engine makes a second, invisible input for each other field,
///   in a form of its own. The browser can fill either.
///
/// So a made-up `focus` goes no further, and a text that the app does not know, in either input, is the browser's: the
/// field takes it at once, or at the latest when the form is sent ([readBrowserFields]), because a browser may show a
/// password to the page only after the first press. The other way round, a change that the app makes is written to both.
class BrowserField {
  BrowserField({
    required this.id,
    required String hint,
    required this.controller,
    required this.node,
    required this.onFilled,
  }) : _kind = _kinds[hint] ?? hint {
    _start();
    _fields.add(this);
    controller.addListener(_write);
    prepare();
  }

  static final _fields = <BrowserField>[];
  static bool _listening = false;

  /// The identifier of the field in the semantics tree.
  final String id;
  final TextEditingController controller;
  final FocusNode node;

  /// The browser filled the field; the [controller] has the text already.
  final void Function(String text) onFilled;
  final String _kind;

  _Input? _own;
  Timer? _again;
  bool _reading = false;

  /// Says to the browser what the field is, as soon as its input is in the page: the engine does so at the first focus.
  void prepare([int tries = 10]) {
    _again?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_fields.contains(this)) return;
      final input = _input;
      if (input == null) {
        if (tries > 0) _again = Timer(const Duration(milliseconds: 50), () => prepare(tries - 1));
        return;
      }
      // With a name, the engine leaves both as they are.
      if (input.name != _kind) {
        input
          ..name = _kind
          ..autocomplete = _kind;
      }
      if (input.value.isEmpty) _write();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  _Input? get _input {
    if (_own?.isConnected ?? false) return _own;
    // While one screen takes the place of another, the page can hold two inputs of this name. The other screen's text
    // must not come into this field.
    final found = _findAll('[flt-semantics-identifier="${_escape(id)}"] input');
    for (var i = 0; i < found.length; i++) {
      final input = found.item(i);
      if (!_fields.any((field) => field != this && field._own == input)) return _own = input;
    }
    return _own = null;
  }

  List<_Input> get _inputs {
    // Until the last screen has gone, the copies are of its form.
    if (_fields.any((field) => field != this && field._kind == _kind)) return [?_input];
    final copies = _findAll('$_forms input[name="$_kind"]');
    return [?_input, for (var i = 0; i < copies.length; i++) copies.item(i)];
  }

  void _write() {
    // The engine writes to the field that has the focus.
    if (_reading || node.hasFocus) return;
    for (final input in _inputs) {
      if (input.value != controller.text) input.value = controller.text;
    }
  }

  void _read() {
    // Letters that are not complete yet are not the browser's.
    if (controller.value.isComposingRangeValid) return;
    for (final input in _inputs) {
      final text = input.value;
      if (text.isNotEmpty && text != controller.text) return _take(text);
    }
  }

  void _take(String text) {
    _reading = true;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _reading = false;
    _write();
    onFilled(text);
  }

  void dispose() {
    _again?.cancel();
    _fields.remove(this);
    controller.removeListener(_write);
    // Nothing that was typed stays in the page.
    _own?.value = '';
    _own = null;
    // The next screen can have a field of the same name: now it finds its input.
    for (final field in _fields) {
      if (field.id == id) field.prepare();
    }
    // The copies are of this form: the next one has none before a field of it has the focus.
    final left = _findAll(_fields.isEmpty ? '$_forms, $_forms input' : '$_forms input[name="$_kind"]');
    for (var i = 0; i < left.length; i++) {
      left.item(i)
        ..value = ''
        ..remove();
    }
  }

  static void _start() {
    if (_listening) return;
    _listening = true;
    void on(String type, void Function(_Event event) then) => _listen(type, then.toJS, true);

    for (final type in ['focus', 'blur']) {
      on(type, (event) {
        final target = event.target;
        if (target == null || !_fields.any((field) => field._own == target)) return;
        final isReal = (_active == target) == (type == 'focus');
        if (!isReal) event.stopImmediatePropagation();
      });
    }
    for (final type in ['input', 'change']) {
      on(type, (event) {
        for (final field in [..._fields]) {
          // The engine follows the field that has the focus.
          if (field.node.hasFocus) continue;
          for (final input in field._inputs) {
            if (input == event.target && input.value != field.controller.text) field._take(input.value);
          }
        }
      });
    }
    // Before the engine: a real focus writes the field's text over what the browser put there.
    for (final type in ['pointerdown', 'keydown', 'focusin']) {
      on(type, (_) => readBrowserFields());
    }
  }
}

/// Takes over what a password manager put into the fields of the browser. A form with a password calls it first when it
/// is sent.
void readBrowserFields() {
  for (final field in [...BrowserField._fields]) {
    field._read();
  }
}
