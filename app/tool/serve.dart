// Serves a release build of the web app on loopback, with the API on the same origin.
//
//   dart run tool/serve.dart [folder]     default: build/web
import 'dart:io';

import 'web_origin.dart';

Future<void> main(List<String> args) async {
  final folder = Directory(args.firstOrNull ?? 'build/web');
  if (!File('${folder.path}/index.html').existsSync()) {
    stderr.writeln('No build in ${folder.path}: run `mise run app:build` or `mise run app:build:sheet` first.');
    exit(1);
  }
  final files = GzipFiles();
  await files.prepare(folder);
  final origin = await WebOrigin.start(
    port: int.parse(Platform.environment['APP_PORT'] ?? '5180'),
    backend: Uri.parse(Platform.environment['HOMEGANIZR_BACKEND_URL'] ?? 'http://localhost:8080'),
    app: (_) => serveBuild(folder, files: files),
  );
  stdout.writeln('Serving ${folder.path} at http://localhost:${origin.port}');
}
