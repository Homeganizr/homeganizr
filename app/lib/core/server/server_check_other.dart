import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_name.dart';
import 'server_check.dart';

/// Far more than `{"open": true}` needs.
const _mostBytes = 4096;

/// Asks with a client of its own: the address is not trusted yet, so it gets no cookie, and nothing it answers is kept.
///
/// It reads what anybody may read: whether a household may be started here. No other software answers that there.
Future<ServerAnswer> checkServer(
  String origin, {
  Duration patience = const Duration(seconds: 10),
  SecurityContext? trusted,
}) async {
  final client = HttpClient(context: trusted)..userAgent = appName();
  try {
    return await _ask(client, Uri.parse('$origin/api/v1/household-creation')).timeout(patience);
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
  if (status != 200) return ServerAnswer.other;
  final bytes = <int>[];
  await for (final part in answer) {
    bytes.addAll(part);
    if (bytes.length > _mostBytes) return ServerAnswer.other;
  }
  try {
    return switch (jsonDecode(utf8.decode(bytes))) {
      {'open': bool _} => ServerAnswer.ready,
      _ => ServerAnswer.other,
    };
  } on FormatException {
    return ServerAnswer.other;
  }
}
