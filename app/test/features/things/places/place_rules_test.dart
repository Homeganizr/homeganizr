import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/household/place_tree.dart';
import 'package:homeganizr/features/things/places/place_rules.dart';

import 'entries.dart';

PlaceTree tree(List<Map<String, Object?>> places) => PlaceTree([for (final place in places) Place.fromJson(place)]);

void main() {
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
