import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'window_other.dart' if (dart.library.js_interop) 'window_web.dart' as window;

part 'window.g.dart';

/// Calls `gone` each time the window is hidden or closed, until the function that it returns is called. There may be no
/// later moment: a timer does not run any more, so send at once (`sendAtOnce` in core/api/api.dart).
typedef WatchWindow = void Function() Function(void Function() gone);

@Riverpod(keepAlive: true)
WatchWindow watchWindow(Ref ref) => window.watchWindow;

/// Whether the system stops the app while it is in the background, and lets its connections die without a word: on a
/// phone. A test of the browser's behavior replaces it.
@Riverpod(keepAlive: true)
bool stopsInBackground(Ref ref) => window.stopsInBackground;

/// The page in the browser. All answer false where there is none: on a phone.
class BrowserPage {
  const BrowserPage();

  /// Whether there is a page to load again.
  bool get canReload => window.canReload;

  /// Loads the page again, with the app that the server has now.
  bool reload() => window.reload();

  /// Opens an address of the app as a fresh page.
  bool open(String path) => window.open(path);

  /// Whether there is a browser to open a tab in.
  bool get canOpenTab => window.canOpenTab;

  /// Opens [url] in a new tab, which cannot reach back to this one.
  bool openTab(String url) => window.openTab(url);
}

@Riverpod(keepAlive: true)
BrowserPage browserPage(Ref ref) => const BrowserPage();
