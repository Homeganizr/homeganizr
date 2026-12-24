// Runs the web app in debug mode with the API on the same origin. Arguments go on to `flutter run`.
//
// Flutter's own development server can forward HTTP requests but not a WebSocket, which the live connection needs.
import 'dart:io';

import 'web_origin.dart';

Future<void> main(List<String> args) async {
  final inner = await _freePort();
  final flutter = Uri.parse('http://localhost:$inner');
  final origin = await WebOrigin.start(
    port: int.parse(Platform.environment['APP_PORT'] ?? '5180'),
    backend: Uri.parse(Platform.environment['HOMEGANIZR_BACKEND_URL'] ?? 'http://localhost:8080'),
    app: (client) =>
        (request) => forward(request, flutter, client),
  );
  stdout.writeln('\nOpen http://localhost:${origin.port} (not the address that Flutter prints below).\n');

  final child = await Process.start('flutter', [
    'run',
    '--device-id=web-server',
    '--web-hostname=localhost',
    '--web-port=$inner',
    '--no-web-resources-cdn',
    ...args,
  ], mode: ProcessStartMode.inheritStdio);
  // Ctrl-C reaches Flutter too, which then stops by itself. Wait for it.
  ProcessSignal.sigint.watch().listen((_) {});
  ProcessSignal.sigterm.watch().listen((_) => child.kill());
  final code = await child.exitCode;
  await origin.close();
  exit(code);
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}
