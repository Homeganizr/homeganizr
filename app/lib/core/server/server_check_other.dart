import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_name.dart';
import 'server_check.dart';

/// Far more than the refusal needs.
const _mostBytes = 4096;

/// Asks with a client of its own: the address is not trusted yet, so it gets no cookie, and nothing it answers is kept.
///
/// It asks who is signed in. Nobody is, and no other software refuses that with the same code.
///
/// It leaves the version header out on purpose: the first request after the change of server finds out that the app is
/// too old.
Future<ServerAnswer> checkServer(
  String origin, {
  Duration patience = const Duration(seconds: 10),
  SecurityContext? trusted,
}) async {
  final client = HttpClient(context: trusted)..userAgent = appName();
  try {
    return await _ask(client, Uri.parse('$origin/api/v1/me')).timeout(patience);
  } on TlsException catch (error) {
    // Any other failure of the handshake comes from a port that does not speak https.
    return '$error'.contains('CERTIFICATE') ? ServerAnswer.untrusted : ServerAnswer.none;
  } on Exception {
    return ServerAnswer.none;
  } finally {
    client.close(force: true);
  }
}

Future<ServerAnswer> _ask(HttpClient client, Uri address) async {
  final request = await client.getUrl(address);
  request
    ..followRedirects = false
    ..headers.set(HttpHeaders.acceptHeader, 'application/json');
  final answer = await request.close();
  final status = answer.statusCode;
  if (status >= 300 && status < 400) return ServerAnswer.elsewhere;
  if (status >= 500) return ServerAnswer.notReady;
  if (status != 401) return ServerAnswer.other;
  final bytes = <int>[];
  await for (final part in answer) {
    bytes.addAll(part);
    if (bytes.length > _mostBytes) return ServerAnswer.other;
  }
  try {
    return switch (jsonDecode(utf8.decode(bytes))) {
      {'code': 'not_signed_in'} => ServerAnswer.ready,
      _ => ServerAnswer.other,
    };
  } on FormatException {
    return ServerAnswer.other;
  }
}
