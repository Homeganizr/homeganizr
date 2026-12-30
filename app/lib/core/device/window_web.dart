import 'dart:js_interop';

@JS('window')
external _Window get _window;

@JS('document')
external _Document get _document;

extension type _Target._(JSObject _) implements JSObject {
  external void addEventListener(String type, JSFunction listener);
  external void removeEventListener(String type, JSFunction listener);
}

extension type _Window._(JSObject _) implements _Target {
  external _Location get location;
  external void open(String url, String target, String features);
}

extension type _Document._(JSObject _) implements _Target {
  external String get visibilityState;
}

extension type _Location._(JSObject _) implements JSObject {
  external void reload();
  external void assign(String url);
}

/// The browser's own events, not Flutter's: they are heard while the page still runs.
void Function() watchWindow(void Function() gone) {
  final onPageHide = ((JSObject _) => gone()).toJS;
  final onVisibility = ((JSObject _) {
    if (_document.visibilityState == 'hidden') gone();
  }).toJS;
  _window.addEventListener('pagehide', onPageHide);
  _document.addEventListener('visibilitychange', onVisibility);
  return () {
    _window.removeEventListener('pagehide', onPageHide);
    _document.removeEventListener('visibilitychange', onVisibility);
  };
}

const stopsInBackground = false;

const canReload = true;

bool reload() {
  _window.location.reload();
  return true;
}

bool open(String path) {
  _window.location.assign(path);
  return true;
}

const canOpenTab = true;

bool openTab(String url) {
  _window.open(url, '_blank', 'noopener,noreferrer');
  return true;
}
