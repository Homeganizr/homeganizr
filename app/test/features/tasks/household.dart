/// A household for the tests of the filter: Sam, who is signed in, Alex and Robin, with a kitchen and a garage.
library;

import 'package:go_router/go_router.dart';

import '../support.dart';

const sam = '0198a000-0000-7000-8000-000000000001';
const alex = '0198a000-0000-7000-8000-000000000002';
const robin = '0198a000-0000-7000-8000-000000000003';
const gone = '0198a000-0000-7000-8000-0000000000ff';
const home = '0198b000-0000-7000-8000-000000000000';
const kitchen = '0198b000-0000-7000-8000-000000000001';
const garage = '0198b000-0000-7000-8000-000000000002';

Map<String, Object?> person(String id, String name) => {'id': id, 'name': name, 'colour': 'lime', 'owner': false};
Map<String, Object?> room(String id, String name) => {'id': id, 'parent_id': home, 'name': name};

final everybody = [person(sam, 'Sam'), person(alex, 'Alex'), person(robin, 'Robin')];
final everywhere = [
  {'id': home, 'name': 'Home'},
  room(kitchen, 'Kitchen'),
  room(garage, 'Garage'),
];

const membersRead = 'GET /api/v1/members';
const placesRead = 'GET /api/v1/places';

/// Answers the reads of the household, and gives what `GET /api/v1/me` says of Sam.
Map<String, Object?> household(Core core, {List<Object?>? members, List<Object?>? places}) {
  core.server.handlers[membersRead] ??= (_) => json(200, members ?? everybody);
  core.server.handlers[placesRead] ??= (_) => json(200, places ?? everywhere);
  return member(id: sam);
}

/// [openApp] for a screen with the filter, when the test is not about the people and the rooms: nobody else, no room.
Future<GoRouter> openList(Core core, String path, {required Map<String, Object?> me}) {
  household(core, members: const [], places: const []);
  return openApp(core, path, me: me);
}
