import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/server/app_version.dart';

void main() {
  test('versions are compared number by number', () {
    for (final (version, other, older) in [
      ('0.0.9', '0.0.10', true),
      ('0.0.10', '0.0.9', false),
      ('1.2.3', '1.2.3', false),
      ('1.9.9', '2.0.0', true),
      ('2.0.0', '1.9.9', false),
      ('1.1.9', '1.2.0', true),
      ('dev', '1.0.0', false),
      ('1.0.0', '', false),
      ('1.0', '2.0.0', false),
      ('1.0.0', '9999999999.0.0', false),
    ]) {
      expect(isOlder(version, other), older, reason: '$version beside $other');
    }
  });

  test('only a release names a version', () {
    for (final (release, version) in [
      ('v1.2.3', '1.2.3'),
      ('1.2.3', '1.2.3'),
      ('dev', null),
      ('0f3a9c1', null),
      ('v1.2.3-rc.1', null),
      ('v1.2.3-4-g0f3a9c1', null),
      ('v1.2.3-dirty', null),
      ('v1.2', null),
      ('v1.2.9999999999', null),
      ('', null),
    ]) {
      expect(versionOfRelease(release), version, reason: release);
    }
  });
}
