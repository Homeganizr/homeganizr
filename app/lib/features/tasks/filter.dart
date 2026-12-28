import 'package:flutter/foundation.dart';

/// The Who and Room filter of the lists of tasks, and how it stands in the address: `?who=me`, `?who=none`,
/// `?who=<member id>`, `?room=<room id>`. Everyone and any room leave nothing there.
@immutable
class TaskFilter {
  const TaskFilter({this.who = all, this.room = all});

  /// What the query of an address asks for.
  ///
  /// The member's [own] id is [me]. Give [members] and [rooms] (their ids) only when that list is known to be up to date:
  /// an id that is not in it is then dropped. Without the list an id stays. Anything unreadable is the default.
  factory TaskFilter.from(
    Map<String, String> query, {
    String? own,
    Iterable<String>? members,
    Iterable<String>? rooms,
  }) {
    final who = query['who'];
    return TaskFilter(
      who: switch (who) {
        me || nobody => who!,
        final id? when id.toLowerCase() == own?.toLowerCase() => me,
        _ => _known(who, members) ?? all,
      },
      room: _known(query['room'], rooms) ?? all,
    );
  }

  static const all = 'all';
  static const me = 'me';
  static const nobody = 'none';

  /// [all], [me], [nobody] or the id of a member.
  final String who;

  /// [all] or the id of a room.
  final String room;

  bool get active => who != all || room != all;

  TaskFilter copyWith({String? who, String? room}) => TaskFilter(who: who ?? this.who, room: room ?? this.room);

  /// Whether a task passes both parts. One of its [rooms] is enough, and a task without a room passes only "Any room".
  bool matches({required String? assignee, required Iterable<String> rooms, required String? own}) {
    final whoPasses = switch (who) {
      all => true,
      nobody => assignee == null,
      me => own != null && assignee == own,
      _ => assignee == who,
    };
    return whoPasses && (room == all || rooms.contains(room));
  }

  /// [address] with this filter. The rest of its query stays.
  Uri on(Uri address) {
    final query = {...address.queryParameters}
      ..remove('who')
      ..remove('room');
    if (who != all) query['who'] = who;
    if (room != all) query['room'] = room;
    return withQuery(address, query);
  }

  /// Whether [address] says exactly this.
  bool isOn(Uri address) {
    final query = address.queryParameters;
    return query['who'] == (who == all ? null : who) && query['room'] == (room == all ? null : room);
  }

  static String? _known(String? id, Iterable<String>? list) {
    if (id == null || !isId(id)) return null;
    final lower = id.toLowerCase();
    if (list == null) return lower;
    return list.where((known) => known.toLowerCase() == lower).firstOrNull;
  }

  @override
  bool operator ==(Object other) => other is TaskFilter && other.who == who && other.room == room;

  @override
  int get hashCode => Object.hash(who, room);
}

final _id = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false);

/// Whether [text] can be the id of something on the server. An address opened by hand can hold anything.
bool isId(String text) => _id.hasMatch(text);

/// The path of [address] with another query. An empty one leaves no `?`.
Uri withQuery(Uri address, Map<String, String> query) =>
    Uri(path: address.path, queryParameters: query.isEmpty ? null : query);
