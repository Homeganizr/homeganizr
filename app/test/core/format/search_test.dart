import 'package:flutter_test/flutter_test.dart' hide matches;
import 'package:homeganizr/core/format/search.dart';

void main() {
  test('a search ignores case and accents and forgives one typing mistake', () {
    expect(matches('Étagère', 'etag'), isTrue);
    expect(matches('Cupboard', 'cupbaord'), isTrue, reason: 'swapped');
    expect(matches('Cupboard', 'cupbord'), isTrue, reason: 'missing');
    expect(matches('Cupboard', 'cuppboard'), isTrue, reason: 'extra');
    expect(matches('Cupboard', 'cupbxard'), isTrue, reason: 'wrong');
    expect(matches('The big cupboard', 'cupbx'), isTrue, reason: 'the start of a word');
    expect(matches('Cupboard', 'kitchen'), isFalse);
    expect(matches('Cupboard', 'cpubaord'), isFalse, reason: 'two mistakes');
    expect(matches('Attic', 'atx'), isFalse, reason: 'too short for a mistake');
  });
}
