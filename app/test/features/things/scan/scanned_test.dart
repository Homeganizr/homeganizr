import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/things/label/label_address.dart';
import 'package:homeganizr/features/things/scan/scanned.dart';

const _id = '0198b000-0000-7000-8000-00000000abcd';
const _home = 'https://home.example.test';

void main() {
  /// The id, "elsewhere" or "no label".
  String read(String text, {String? origin = _home}) => switch (readLabel(text, origin: origin)) {
    ScannedPlace(:final placeId) => placeId,
    ScannedElsewhere() => 'elsewhere',
    ScannedNoLabel() => 'no label',
  };

  for (final origin in [_home, 'https://home.example.test:8443', 'http://192.168.1.4:8080', 'http://[::1]:8080']) {
    test('the label that the app prints for $origin opens its place', () {
      expect(read(labelAddress(_id, origin: origin), origin: origin), _id);
    });
  }

  for (final (text, what) in [
    ('$_home/things/${_id.toUpperCase()}', _id),
    ('HTTPS://HOME.Example.Test/things/$_id', _id),
    ('https://home.example.test:443/things/$_id', _id),

    ('https://other.example.test/things/$_id', 'elsewhere'),
    ('https://home.example.test.evil.test/things/$_id', 'elsewhere'),
    ('https://home.example.test:8443/things/$_id', 'elsewhere'),
    ('http://home.example.test/things/$_id', 'elsewhere'),
    ('http://home.example.test:443/things/$_id', 'elsewhere'),

    ('https://sam@home.example.test/things/$_id', 'no label'),
    ('https://sam:x@home.example.test/things/$_id', 'no label'),
    ('https://home.example.test@evil.test/things/$_id', 'no label'),
    (r'https://evil.test\@home.example.test/things/' + _id, 'no label'),
    ('//home.example.test/things/$_id', 'no label'),
    ('/things/$_id', 'no label'),
    (_id, 'no label'),
    ('$_home//things/$_id', 'no label'),
    ('$_home/things//$_id', 'no label'),
    ('$_home/things%2F$_id', 'no label'),
    ('$_home/things/%30${_id.substring(1)}', 'no label'),
    ('https://home%2Eexample.test/things/$_id', 'no label'),
    ('$_home/house/../things/$_id', 'no label'),
    ('$_home/things/$_id/', 'no label'),
    ('$_home/things/$_id/label', 'no label'),
    ('$_home/things/$_id?', 'no label'),
    ('$_home/things/$_id?from=/x', 'no label'),
    ('$_home/things/$_id#', 'no label'),
    ('$_home/things/$_id#token', 'no label'),
    ('$_home/things/$_id\n', 'no label'),
    (' $_home/things/$_id', 'no label'),
    ('$_home/things/items/$_id', 'no label'),
    ('$_home/things/cupboard', 'no label'),
    ('$_home/things/', 'no label'),
    ('javascript:$_home/things/$_id', 'no label'),
    ('homeganizr://home.example.test/things/$_id', 'no label'),
    ('https://:443/things/$_id', 'no label'),
    ('https://home.example.test:65535/things/$_id', 'elsewhere'),
    ('https://home.example.test:65536/things/$_id', 'no label'),
    ('https://home.example.test:${'9' * 23}/things/$_id', 'no label'),
    ('https://other.example.test:${'9' * 23}/things/$_id', 'no label'),
    ('https://home.example.test:x/things/$_id', 'no label'),
    ('https:///things/$_id', 'no label'),
    ('WIFI:S:home;T:WPA;P:secret;;', 'no label'),
    ('', 'no label'),
    ('https://${'a' * 3000}.test/things/$_id', 'no label'),
    ('x' * 100000, 'no label'),
  ]) {
    final shown = text.length > 80 ? '${text.substring(0, 80)}…' : text;
    test('"$shown" is $what', () => expect(read(text), what));
  }

  test('without a server of its own, the app opens nothing', () {
    expect(read('$_home/things/$_id', origin: null), 'elsewhere');
  });
}
