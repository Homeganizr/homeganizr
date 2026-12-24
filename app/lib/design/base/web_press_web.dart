import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/scheduler.dart';

@JS('window.addEventListener')
external void _listen(String type, JSFunction listener, bool capture);

extension type _Event._(JSObject _) implements JSObject {
  external _Element? get target;
  external bool get ctrlKey;
  external bool get metaKey;
  external bool get shiftKey;
  external void preventDefault();
  external void stopPropagation();
}

extension type _Element._(JSObject _) implements JSObject {
  external JSFunction? get closest;
  @JS('closest')
  external _Element? find(String selector);
  external void removeAttribute(String name);
  external String? getAttribute(String name);
  external void focus(_FocusOptions options);
  external bool get isConnected;
}

extension type _FocusOptions._(JSObject _) implements JSObject {
  external factory _FocusOptions({bool preventScroll});
}

@JS('document.querySelector')
external _Element? _find(String selector);

@JS('document.activeElement')
external _Element? get _active;

@JS('document.body')
external _Element? get _body;

@JS('CSS.escape')
external String _escape(String text);

/// Moves the browser's own focus to the control with this [identifier].
///
/// The web engine does so by itself, but not for a control that is disabled, and a busy control says that it is. The
/// focus would stay on the control before it, and a screen reader would say nothing.
void focusInBrowser(String identifier) =>
    _find('[flt-semantics-identifier="${_escape(identifier)}"]')?.focus(_FocusOptions(preventScroll: true));

/// The names of the controls that leave the browser's focus where it is when a pointer presses them.
final browserFocusKeepers = <String>{};

/// The one of [browserFocusKeepers] that a pointer went down on.
String? _keeperDown;

String? _keeperAt(_Event event) {
  final target = event.target;
  if (browserFocusKeepers.isEmpty || target?.closest == null) return null;
  final name = target!.find('[flt-semantics-identifier]')?.getAttribute('flt-semantics-identifier');
  return browserFocusKeepers.contains(name) ? name : null;
}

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
///
/// It also keeps the focus on a control whose row moves. See [_keepFocusOfMoved].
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
  _listen(
    'mousedown',
    ((_Event event) {
      _keeperDown = _keeperAt(event);
      if (_keeperDown != null) event.preventDefault();
    }).toJS,
    true,
  );
  // The web engine gives the focus to what is clicked. The app has seen the pointer already; a click without one, from a
  // screen reader, goes through.
  _listen(
    'click',
    ((_Event event) {
      if (_keeperDown != null && _keeperAt(event) == _keeperDown) event.stopPropagation();
      _keeperDown = null;
    }).toJS,
    true,
  );
  _listen('focusout', _keepFocusOfMoved.toJS, true);
}

/// When rows change their order, the web engine takes the invisible element of one of them out of the page and puts it
/// back elsewhere. The browser takes the focus from an element that is taken out, and the engine then tells the app that
/// the whole window lost it: the arrow key that moved a row up would move it once, and never again.
///
/// Elements are only moved inside a frame. No person can move the focus there, so such a loss is kept from the engine,
/// and the element gets the focus back once it is in its new spot. A text field is left alone: the engine looks after it.
void _keepFocusOfMoved(_Event event) {
  if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.persistentCallbacks) return;
  final target = event.target;
  // The app itself gave the focus to something else.
  if (target?.closest == null || _active != _body || target!.find('input, textarea') != null) return;
  event.stopPropagation();
  scheduleMicrotask(() {
    if (target.isConnected && _active == _body) target.focus(_FocusOptions(preventScroll: true));
  });
}
