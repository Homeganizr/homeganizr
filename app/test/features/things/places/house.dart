/// The places of a household as the server writes them. The id of a place is its name in small letters.
library;

Map<String, Object?> place(String name, [String? parent]) => {
  'id': name.toLowerCase(),
  'name': name,
  'parent_id': ?parent,
};

final home = place('Home');

/// Home, four rooms, a cupboard in the garage and a shelf in it.
final house = [
  home,
  place('Kitchen', 'home'),
  place('Garage', 'home'),
  place('Cupboard', 'garage'),
  place('Shelf', 'cupboard'),
  place('Attic', 'home'),
  place('Garden', 'home'),
];

const listPlaces = 'GET /api/v1/places';
