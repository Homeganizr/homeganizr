/// What `main` waits for before the app is drawn.
library;

export 'start_other.dart' if (dart.library.js_interop) 'start_web.dart';
