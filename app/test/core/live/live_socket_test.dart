import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/live/live.dart';
import 'package:homeganizr/core/server/app_version.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';

/// The app's own socket against a real server on this computer. No widget test is in this file: the binding of one would
/// answer in the place of the server.
void main() {
  /// The address that reaches the server when the app, of [version], opens its live connection.
  Future<String> asked(String? version) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final address = Completer<String>();
    server.listen((request) {
      address.complete('${request.uri}');
      request.response.statusCode = HttpStatus.notFound;
      unawaited(request.response.close());
    });
    final record = ServerRecord()..moveTo('http://127.0.0.1:${server.port}');
    final container = ProviderContainer.test(
      overrides: [serverRecordProvider.overrideWithValue(record), appVersionProvider.overrideWithValue(version)],
    );
    final socket = container.read(liveSocketProvider)(onFrame: (_) {}, onLost: () {});
    addTearDown(socket.close);
    return address.future.timeout(const Duration(seconds: 10));
  }

  test('the live connection tells the server which version of the app asks', () async {
    expect(await asked('1.2.3'), '/api/v1/live?app_version=1.2.3');
  });

  test('without a known version it says nothing about it', () async {
    expect(await asked(null), '/api/v1/live');
  });
}
