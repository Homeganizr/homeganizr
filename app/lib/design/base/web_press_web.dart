import 'dart:js_interop';

@JS('window.addEventListener')
external void _listen(String type, JSFunction listener, bool capture);

extension type _Event._(JSObject _) implements JSObject {
  external _Element? get target;
  external bool get ctrlKey;
  external bool get metaKey;
  external bool get shiftKey;
  external void preventDefault();
}

extension type _Element._(JSObject _) implements JSObject {
  external JSFunction? get closest;
  @JS('closest')
  external _Element? find(String selector);
  external void removeAttribute(String name);
  external void focus(_FocusOptions options);
}

extension type _FocusOptions._(JSObject _) implements JSObject {
  external factory _FocusOptions({bool preventScroll});
}

@JS('document.querySelector')
external _Element? _find(String selector);

@JS('CSS.escape')
external String _escape(String text);

/// Moves the browser's own focus to the control with this [identifier].
///
/// The web engine does so by itself, but not for a control that is disabled, and a busy control says that it is. The
/// focus would stay on the control before it, and a screen reader would say nothing.
void focusInBrowser(String identifier) =>
    _find('[flt-semantics-identifier="${_escape(identifier)}"]')?.focus(_FocusOptions(preventScroll: true));

bool _done = false;

/// Makes a press show at once in the browser, and a link stay in the app.
///
/// Flutter lays an invisible element over each control, for screen readers. When a pointer goes down on one that can be
/// pressed (it has the attribute `flt-tappable`), Flutter's web engine keeps the pointer events back until the click, or
/// for 200 ms. A quick click then never shows the key go down. Without the attribute the engine passes the events on at
/// once. It still drops the click that follows them, and it still takes a click that comes alone, which is how a screen
/// reader presses. The attribute has no other use.
///
/// A link has an address, so that a reader says "link" and the browser can open it in a new tab. A plain click must not
/// load that address: the app goes there itself.
void preparePresses() {
  if (_done) return;
  _done = true;
  _listen(
    'pointerdown',
    ((_Event event) {
      final target = event.target;
      if (target?.closest != null) target!.find('[flt-tappable]')?.removeAttribute('flt-tappable');
    }).toJS,
    true,
  );
  _listen(
    'click',
    ((_Event event) {
      final target = event.target;
      if (target?.closest == null || event.ctrlKey || event.metaKey || event.shiftKey) return;
      if (target!.find('flt-semantics-host a[href], a[href][id^="flt-semantic-node"]') != null) event.preventDefault();
    }).toJS,
    true,
  );
}
