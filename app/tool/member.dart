// Creates a household with one member on this checkout's development backend, the way a person does: the sign-up
// request, the email in Mailpit, the confirmation. `mise run dev` must be running. Development only.
//
//   dart run tool/member.dart [email]     the password is always `password` below
import 'dart:convert';
import 'dart:io';

const password = 'homeganizr-dev-only';

Future<void> main(List<String> args) async {
  final email = args.firstOrNull ?? 'sam@example.test';
  final backend = Uri.parse(Platform.environment['HOMEGANIZR_BACKEND_URL'] ?? 'http://localhost:8080');
  final mailpit = Uri.parse('http://localhost:${Platform.environment['MAILPIT_WEB_PORT'] ?? '8025'}');
  final client = HttpClient();
  final started = DateTime.now().toUtc().subtract(const Duration(seconds: 1));

  await _send(client, backend.resolve('/api/v1/household-confirmations'), {
    'name': 'Sam',
    'email': email,
    'password': password,
    'time_zone': 'Europe/Paris',
  });
  final token = await _token(client, mailpit, email, started);
  if (token == null) {
    stderr.writeln('No confirmation email for $email. The address may have a member already.');
    exit(1);
  }
  await _send(client, backend.resolve('/api/v1/household-confirmations/confirm'), {
    'token': token,
    'password': password,
  });
  client.close();
  stdout.writeln('Created $email, password $password');
}

Future<Object?> _send(HttpClient client, Uri address, [Object? body]) async {
  final request = await client.openUrl(body == null ? 'GET' : 'POST', address);
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final text = await utf8.decodeStream(response);
  if (response.statusCode >= 300) {
    stderr.writeln('${address.path}: ${response.statusCode} $text');
    exit(1);
  }
  return text.isEmpty ? null : jsonDecode(text);
}

/// The token in the newest confirmation email to [email] since [started].
Future<String?> _token(HttpClient client, Uri mailpit, String email, DateTime started) async {
  for (var tries = 0; tries < 50; tries++) {
    final search = mailpit.replace(path: '/api/v1/search', queryParameters: {'query': 'to:$email'});
    if (await _send(client, search) case {'messages': final List<Object?> messages}) {
      for (final message in messages) {
        if (message case {'ID': final String id, 'Created': final String created}
            when DateTime.parse(created).isAfter(started)) {
          if (await _send(client, mailpit.resolve('/api/v1/message/$id')) case {'Text': final String text}) {
            final token = RegExp(r'/confirm#token=([\w-]+)').firstMatch(text)?[1];
            if (token != null) return token;
          }
        }
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  return null;
}
