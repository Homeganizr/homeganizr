// Sets up the household of this checkout's development backend, the way its first person does: with the server's setup
// code. The backend of `mise run dev` must be running. Development only.
//
//   dart run tool/member.dart [email]     the password is always `password` below
import 'dart:convert';
import 'dart:io';

const password = 'homeganizr-dev-only';

Future<void> main(List<String> args) async {
  final email = args.firstOrNull ?? 'sam@example.test';
  final backend = Uri.parse(Platform.environment['HOMEGANIZR_BACKEND_URL'] ?? 'http://localhost:8080');
  final code = Platform.environment['HOMEGANIZR_SETUP_CODE'];
  if (code == null) _stop('HOMEGANIZR_SETUP_CODE is not set. Run this with `mise run app:member`.');

  final client = HttpClient();
  try {
    final request = await client.postUrl(backend.resolve('/api/v1/setup'));
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'code': code,
        'name': 'Sam',
        'email': email,
        'password': password,
        'time_zone': 'Europe/Paris',
        'language': 'en',
      }),
    );
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    switch (response.statusCode) {
      case 201:
        stdout.writeln('The household is set up. Sign in as $email, password $password');
      case 404:
        _stop(
          'This server has its household already, and it can have only one. Sign in with the email it was set up with.',
        );
      case final status:
        _stop('The server refused ($status): $text');
    }
  } on SocketException {
    _stop('Nothing answers at $backend. Start the backend first, with `mise run dev`.');
  } finally {
    client.close();
  }
}

Never _stop(String why) {
  stderr.writeln(why);
  exit(1);
}
