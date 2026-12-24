import 'dart:js_interop';

@JS('window')
external _Target get _window;

@JS('document')
external _Target get _document;

extension type _Target._(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
  external String get visibilityState;
}

/// The browser's own events, at once: Flutter tells of them through a channel, and tells nothing of `pagehide`.
void Function() watchPageLeaving(void Function() leaving) {
  final hidden = ((JSAny? _) {
    if (_document.visibilityState == 'hidden') leaving();
  }).toJS;
  final gone = ((JSAny? _) => leaving()).toJS;
  _document.addEventListener('visibilitychange', hidden);
  _window.addEventListener('pagehide', gone);
  return () {
    _document.removeEventListener('visibilitychange', hidden);
    _window.removeEventListener('pagehide', gone);
  };
}
