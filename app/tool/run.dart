// Development, all of it: the server, and the app in debug mode, at one address. `mise run dev` starts it and sets the
// server's environment. Arguments go on to `flutter run`.
//
// Flutter's own development server can forward HTTP requests but not a WebSocket, which the live connection needs.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'web_origin.dart';

Future<void> main(List<String> args) async {
  final inner = await _freePort();
  final flutter = Uri.parse('http://localhost:$inner');
  final port = int.parse(Platform.environment['APP_PORT'] ?? '5180');
  final WebOrigin origin;
  try {
    origin = await WebOrigin.start(
      port: port,
      backend: Uri.parse(Platform.environment['HOMEGANIZR_BACKEND_URL'] ?? 'http://localhost:8080'),
      app: (client) =>
          (request) => forward(request, flutter, client),
    );
  } on SocketException catch (error) {
    stderr.writeln('Port $port (APP_PORT) is not free: ${error.message}. Does `mise run dev` run already?');
    exit(1);
  }

  // Not `go run`: it does not pass a signal on, and would leave the server behind.
  final build = await Process.start(
    'go',
    ['build', '-o', '../bin/homeganizr-dev', './cmd/homeganizr'],
    workingDirectory: '../backend',
    mode: ProcessStartMode.inheritStdio,
  );
  if (await build.exitCode != 0) exit(1);

  // Its own streams, so that the keys go to Flutter only.
  final server = await Process.start('bin/homeganizr-dev', ['serve'], workingDirectory: '..');
  await server.stdin.close();
  _lines(server.stdout, stdout);
  _lines(server.stderr, stderr);

  stdout.writeln('\nOpen http://localhost:$port (not the address that Flutter prints below).\n');
  final app = await Process.start('flutter', [
    'run',
    '--device-id=web-server',
    '--web-hostname=localhost',
    '--web-port=$inner',
    '--no-web-resources-cdn',
    ...args,
  ], mode: ProcessStartMode.inheritStdio);

  void stop() {
    app.kill();
    server.kill();
  }

  // Ctrl-C in a terminal, or closing it, reaches all of them. A signal to this process alone does not.
  for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm, ProcessSignal.sighup]) {
    signal.watch().listen((_) => stop());
  }
  // One does not go on without the other.
  final code = await Future.any([app.exitCode, server.exitCode]);
  stop();
  await Future.wait([app.exitCode, server.exitCode]);
  await origin.close();
  exit(code);
}

void _lines(Stream<List<int>> from, IOSink to) => from
    .transform(const Utf8Decoder(allowMalformed: true))
    .transform(const LineSplitter())
    .listen((line) => to.writeln(line));

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}
