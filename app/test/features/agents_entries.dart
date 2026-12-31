/// Agent access as the server writes it.
library;

List<Map<String, Object?>> _tools(String group, List<String> names, {required bool changes}) => [
  for (final name in names) {'name': name, 'group': group, 'changes': changes},
];

/// A part of the server's list of tools, in its order.
final tools = [
  ..._tools('reading', ['get_me', 'get_now'], changes: false),
  ..._tools('tasks', ['complete_occurrence', 'delete_task'], changes: true),
  ..._tools('things', ['list_items'], changes: false),
  ..._tools('things', ['delete_place'], changes: true),
  ..._tools('you', ['update_me'], changes: true),
];

Map<String, Object?> limits({bool enabled = true, int version = 1, List<String> off = const [], List<Object?>? all}) =>
    {'enabled': enabled, 'version': version, 'disabled_tools': off, 'tools': all ?? tools};

/// Its moments are at noon, so that they are on the same day in every time zone near ours.
Map<String, Object?> token(
  String name, {
  String access = 'read_write',
  int tools = 7,
  String state = 'active',
  String expires = '2031-03-01',
  String? revoked,
  String? lastUsed,
}) => {
  'id': 'id-$name',
  'name': name,
  'access': access,
  'tools': [for (var i = 0; i < tools; i++) 'tool_$i'],
  'state': state,
  'created_at': '2030-12-01T12:00:00Z',
  'expires_at': '${expires}T12:00:00Z',
  if (revoked != null) 'revoked_at': '${revoked}T12:00:00Z',
  if (lastUsed != null) 'last_used_at': '${lastUsed}T12:00:00Z',
};

/// A connected assistant.
Map<String, Object?> connection(
  String name, {
  String? site,
  String access = 'read_write',
  String connected = '2030-12-01',
  String? lastUsed,
}) => {
  'id': 'id-$name',
  'name': name,
  'site': ?site,
  'access': access,
  'created_at': '${connected}T12:00:00Z',
  if (lastUsed != null) 'last_used_at': '${lastUsed}T12:00:00Z',
};
