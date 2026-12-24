import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'app.dart';
import 'core/licences.dart';

void main() {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // The same addresses as the React app: /now, never /#/now.
  usePathUrlStrategy();
  // On web, Flutter draws on a canvas. Without this line, screen readers and the browser tests find nothing until
  // someone presses a hidden "Enable accessibility" button. The handle is kept for the life of the app.
  binding.ensureSemantics();
  registerFontLicences();
  // A query tries again by itself (core/query/query.dart). Without this line, Riverpod would do it too.
  runApp(ProviderScope(retry: (_, _) => null, child: const HomeganizrApp()));
}
