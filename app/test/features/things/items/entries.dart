/// Places and items as the server writes them. Everything is named by its id.
library;

const home = {'id': 'home', 'name': 'Home'};
const garage = {'id': 'garage', 'name': 'Garage', 'parent_id': 'home'};

Map<String, Object?> item(String name, {int? quantity, int? minimum, String? expires, String place = 'garage'}) => {
  'id': name.toLowerCase(),
  'place_id': place,
  'name': name,
  'quantity': ?quantity,
  'minimum': ?minimum,
  'expires_on': ?expires,
};

Map<String, Object?> located(String name, {int? quantity, int? minimum, String? expires}) => {
  ...item(name, quantity: quantity, minimum: minimum, expires: expires),
  'path': [home, garage],
};

/// The answer to a read of one item: with the tasks that name it.
Map<String, Object?> detail(Map<String, Object?> item, {List<Object?> tasks = const [], bool more = false}) => {
  ...item,
  'tasks': tasks,
  'more_tasks': more,
};

Map<String, Object?> page(List<Object?> items, {String? next}) => {'items': items, 'next_cursor': ?next};
Map<String, Object?> low(List<Object?> items, {bool more = false}) => {'items': items, 'more': more};
Map<String, Object?> expiring(List<Object?> items, {String today = '2027-03-01', bool more = false}) => {
  'today': today,
  'items': items,
  'more': more,
};
