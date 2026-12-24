import 'dart:js_interop';

@JS('document.querySelectorAll')
external _Inputs _findAll(String selector);

extension type _Inputs._(JSObject _) implements JSObject {
  external int get length;
  external _Input item(int index);
}

extension type _Input._(JSObject _) implements JSObject {
  external set value(String value);
}

/// Empties the hidden copies of what was typed in password fields.
///
/// When a field with `autofillHints` loses the focus, Flutter's web engine puts a copy of its text in a hidden form, so
/// that the browser can offer to keep it. The copy stays there after the field is gone. Flutter's own way to remove it,
/// `TextInput.finishAutofillContext`, first closes the field that the person is typing in, whichever that is, and what
/// they type then is lost. The fields on the screen are not in that form, so this changes none of them.
void emptyPasswordCopies() {
  final copies = _findAll('flt-text-editing-host form input[type="password"]');
  for (var i = 0; i < copies.length; i++) {
    copies.item(i).value = '';
  }
}
