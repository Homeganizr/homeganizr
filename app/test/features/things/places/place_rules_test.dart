import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/household/place_tree.dart';
import 'package:homeganizr/features/things/places/place_rules.dart';

import 'entries.dart';

PlaceTree tree(List<Map<String, Object?>> places) => PlaceTree([for (final place in places) Place.fromJson(place)]);

void main() {
  group('a drop', () {
    test('down goes after the target, up goes before it', () {
      expect(dropOrder(['a', 'b', 'c'], ['a', 'b', 'c'], 'a', 'b'), ['b', 'a', 'c']);
      expect(dropOrder(['a', 'b', 'c'], ['a', 'b', 'c'], 'c', 'b'), ['a', 'c', 'b']);
    });

    test('keeps its direction when the order changed during the drag', () {
      expect(dropOrder(['kitchen', 'garage'], ['garage', 'kitchen'], 'kitchen', 'garage'), isNull);
      expect(dropOrder(['kitchen', 'garage', 'attic'], ['garage', 'attic', 'kitchen'], 'kitchen', 'garage'), [
        'garage',
        'kitchen',
        'attic',
      ]);
    });

    test('sends nothing for a place that is gone, never was, or is dropped on itself', () {
      expect(dropOrder(['a', 'b'], ['a'], 'a', 'b'), isNull);
      expect(dropOrder(['a', 'b'], ['b'], 'a', 'b'), isNull);
      expect(dropOrder(['a', 'b'], ['a', 'b'], 'a', 'z'), isNull);
      expect(dropOrder(['a', 'b'], ['a', 'b'], 'a', 'a'), isNull);
    });

    test('leaves a place that was added during the drag where it is', () {
      expect(dropOrder(['a', 'b'], ['a', 'b', 'new'], 'a', 'b'), ['b', 'a', 'new']);
    });
  });

  test('an order laid over the tree moves what is inside too; a place that it does not name goes last', () {
    final ordered = withOrder(tree(house), 'home', ['garage', 'attic', 'gone', 'kitchen']);
    expect(ordered.all.map((place) => place.id), ['home', 'garage', 'cupboard', 'shelf', 'attic', 'kitchen', 'garden']);
  });

  test('a delete is blocked by a name that would meet itself one level up', () {
    expect(clashOnDelete(tree(house), 'cupboard'), isNull);
    expect(clashOnDelete(tree(house), 'home'), isNull);
    final twin = {...place('Twin', 'garage'), 'name': ' shelf'};
    expect(clashOnDelete(tree([...house, twin]), 'cupboard')?.id, 'shelf');
  });

  test('a name has 1 to 40 characters, an emoji or an accented letter being one', () {
    expect(fitsPlaceName('   '), isFalse);
    for (final one in ['🏠', 'e\u0301']) {
      expect(fitsPlaceName('  ${one * 40} '), isTrue);
      expect(fitsPlaceName(one * 41), isFalse);
    }
  });
}
