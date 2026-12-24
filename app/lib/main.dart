import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import 'app.dart';
import 'core/device/start.dart';
import 'core/licences.dart';
import 'core/report_error.dart';
import 'features/auth/links/email_links.dart';
import 'features/things/left_files.dart';
import 'shell/crash.dart';

void main() {
  // First of all: it takes the secret of a link from an email off the address, before Flutter reads the address. It also
  // makes the addresses those of the React app: /now, never /#/now.
  takeEmailLinks();
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // On web, Flutter draws on a canvas. Without this line, screen readers and the browser tests find nothing until
  // someone presses a hidden "Enable accessibility" button. The handle is kept for the life of the app.
  binding.ensureSemantics();
  reportUncaughtErrors();
  registerFontLicences();
  unawaited(deleteLeftFiles());
  // In a browser nothing is waited for: the app is drawn in the same moment.
  final device = readDevice();
  if (device is Future<List<Override>>) {
    unawaited(device.then(_run));
  } else {
    _run(device);
  }
}

// A query tries again by itself (core/query/query.dart). Without `retry`, Riverpod would do it too.
void _run(List<Override> device) => runApp(
  ProviderScope(
    retry: (_, _) => null,
    overrides: device,
    child: const CrashBoundary(child: HomeganizrApp()),
  ),
);
