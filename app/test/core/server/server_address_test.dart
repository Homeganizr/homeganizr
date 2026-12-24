import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/server/server_address.dart';

String read(String typed, {bool allowHttp = false}) => switch (readServerAddress(typed, allowHttp: allowHttp)) {
  GoodAddress(:final origin) => origin,
  NoAddress() => 'no address',
  OpenAddress() => 'open',
};

void main() {
  for (final (typed, origin) in [
    ('home.example.org', 'https://home.example.org'),
    ('  home.example.org  ', 'https://home.example.org'),
    ('https://home.example.org', 'https://home.example.org'),
    ('https://home.example.org/', 'https://home.example.org'),
    ('HTTPS://Home.Example.ORG', 'https://home.example.org'),
    ('home.example.org:8443', 'https://home.example.org:8443'),
    ('https://home.example.org:443', 'https://home.example.org'),
    ('https://home.example.org:80', 'https://home.example.org:80'),
    ('nas', 'https://nas'),
    ('192.168.1.20:8443', 'https://192.168.1.20:8443'),
    ('https://[2001:DB8::1]:8443', 'https://[2001:db8::1]:8443'),
    ('xn--mnchen-3ya.example', 'https://xn--mnchen-3ya.example'),
  ]) {
    test('"$typed" is $origin', () => expect(read(typed), origin));
  }

  for (final typed in [
    '',
    '   ',
    'https://',
    'https:///',
    'not an address',
    'sam@home.example.org',
    'https://sam:secret@home.example.org',
    'https://home.example.org@other.example',
    'home.example.org/now',
    'https://home.example.org//',
    'https://home.example.org/%2e',
    'home.example.org?a=b',
    'https://home.example.org/?',
    'home.example.org#now',
    r'https://home.example.org\@other.example',
    'münchen.example',
    'https://hоme.example.org', // A Cyrillic letter.
    'home.example.org。',
    'https://h%6fme.example.org',
    'home..example.org',
    '-home.example.org',
    'home_1.example.org',
    'home.example.org:0',
    'home.example.org:70000',
    'home.example.org:port',
    'ftp://home.example.org',
    'javascript://home.example.org',
    'mailto:sam@home.example.org',
    '127.1',
    '0x7f000001',
    '2130706433',
    '300.1.1.1',
    '192.168.01.1',
  ]) {
    test('"$typed" is no address', () => expect(read(typed, allowHttp: true), 'no address'));
  }

  group('http', () {
    for (final typed in [
      'http://localhost:5180',
      'http://127.0.0.1:5180',
      'http://[::1]:5180',
      'http://10.0.2.2:5180',
      'http://nas.local',
      'http://172.16.0.4',
      'http://172.31.255.4',
      'http://192.168.1.20:8080',
    ]) {
      test('$typed is good in development only', () {
        expect(read(typed, allowHttp: true), typed);
        expect(read(typed), 'open');
      });
    }

    for (final typed in [
      'http://home.example.org',
      'http://local',
      'http://localhost.example.org',
      'http://192.168.1.20.example.org',
      'http://172.15.0.4',
      'http://172.32.0.4',
      'http://192.169.1.20',
      'http://8.8.8.8',
      'http://[2001:db8::1]',
    ]) {
      test('$typed is never good', () => expect(read(typed, allowHttp: true), 'open'));
    }
  });
}
