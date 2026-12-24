import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/routing/return_path.dart';

void main() {
  for (final path in [
    '/things/0198b000-0000-7000-8000-000000000001',
    '/things/0198b000-0000-7000-8000-000000000001/label',
    '/tasks?who=me#top',
    '/tasks?q=caf%C3%A9&sort=az',
  ]) {
    test('an address of this app is followed: $path', () => expect(returnPath(path), path));
  }

  for (final path in [
    '//evil.example',
    '//[',
    '//',
    '///',
    '//a:99999',
    '//a b',
    r'/\evil.example',
    r'\\evil.example',
    '/\t/evil.example',
    '/\n//evil.example',
    '/.//evil.example',
    '/a/..//evil.example',
    '/%2F/evil.example',
    '/%5Cevil.example',
    '/tasks/%09x',
    '/signin',
    '/signin?from=%2Fhouse',
    'https://evil.example/x',
    'javascript:alert(1)',
    'tasks',
    '',
    null,
  ]) {
    test('anything else leads to Now: $path', () => expect(returnPath(path), '/now'));
  }
}
