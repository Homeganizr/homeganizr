import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/features/tasks/filter.dart';

import 'household.dart';

void main() {
  TaskFilter read(
    String query, {
    Iterable<String>? members = const [sam, alex],
    Iterable<String>? rooms = const [kitchen],
  }) => TaskFilter.from(Uri.parse('/now?$query').queryParameters, own: sam, members: members, rooms: rooms);

  test('it reads the address', () {
    for (final (query, who, room) in [
      ('', 'all', 'all'),
      ('who=me', 'me', 'all'),
      ('who=none&room=$kitchen', 'none', kitchen),
      ('who=$alex', alex, 'all'),
      ('who=${alex.toUpperCase()}', alex, 'all'),
      ('who=$sam', 'me', 'all'),
      ('who=${sam.toUpperCase()}', 'me', 'all'),
      ('who=$gone', 'all', 'all'),
      ('room=$garage', 'all', 'all'),
    ]) {
      expect(
        read(query),
        TaskFilter(who: who, room: room),
        reason: query,
      );
    }
  });

  test('an id stays while its list is not known, and anything unreadable does not', () {
    expect(read('who=$gone', members: null).who, gone);
    expect(read('room=$garage', rooms: null).room, garage);
    for (final query in [
      'who=',
      'who=all',
      'who=everyone',
      'who=ME',
      'who=1',
      'room=kitchen',
      'room=me',
      'room=none',
    ]) {
      expect(read(query, members: null, rooms: null), const TaskFilter(), reason: query);
    }
  });

  test('it writes the address: the defaults leave nothing, and the rest stays', () {
    String on(String address, TaskFilter filter) => '${filter.on(Uri.parse(address))}';
    expect(on('/tasks?who=me&q=bins&sort=az', const TaskFilter()), '/tasks?q=bins&sort=az');
    expect(on('/now?who=me&room=$kitchen', const TaskFilter()), '/now');
    expect(on('/tasks?q=a%26b', const TaskFilter(who: 'me', room: kitchen)), '/tasks?q=a%26b&who=me&room=$kitchen');
  });

  test('a task passes when who has it matches, and one of its rooms does', () {
    bool passes(TaskFilter filter, String? assignee, List<String> rooms) =>
        filter.matches(assignee: assignee, rooms: rooms, own: sam);
    const mine = TaskFilter(who: TaskFilter.me);
    const nobodys = TaskFilter(who: TaskFilter.nobody);
    const alexs = TaskFilter(who: alex);
    const mineInKitchen = TaskFilter(who: TaskFilter.me, room: kitchen);
    for (final (filter, assignee, rooms, expected) in [
      (const TaskFilter(), null, <String>[], true),
      (const TaskFilter(), alex, [kitchen], true),
      (mine, sam, <String>[], true),
      (mine, alex, <String>[], false),
      (mine, null, <String>[], false),
      (alexs, alex, <String>[], true),
      (alexs, sam, <String>[], false),
      (nobodys, null, <String>[], true),
      (nobodys, sam, <String>[], false),
      (mineInKitchen, sam, [kitchen], true),
      (mineInKitchen, sam, [garage, kitchen], true),
      (mineInKitchen, sam, [garage], false),
      (mineInKitchen, sam, <String>[], false),
      (mineInKitchen, alex, [garage, kitchen], false),
    ]) {
      expect(passes(filter, assignee, rooms), expected, reason: '${filter.who} ${filter.room} $assignee $rooms');
    }
    expect(mine.matches(assignee: null, rooms: const [], own: null), isFalse);
  });
}
