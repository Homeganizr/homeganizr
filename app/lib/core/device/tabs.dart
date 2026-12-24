import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'tabs_other.dart' if (dart.library.js_interop) 'tabs_web.dart' as tabs;

part 'tabs.g.dart';

/// A line between the tabs of one browser. A tab does not hear itself. What is heard is no proof of anything: any
/// script of the page can say it.
abstract interface class TabLine {
  void post(Map<String, Object?> message);
  void close();
}

typedef OpenTabLine = TabLine Function(void Function(Object? message) listen);

@Riverpod(keepAlive: true)
OpenTabLine tabLine(Ref ref) => tabs.openTabLine;
