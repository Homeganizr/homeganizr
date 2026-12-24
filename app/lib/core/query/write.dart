import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/api.dart';
import '../api/gen/homeganizr_api.dart';
import '../api/server_message.dart';
import '../report_error.dart';
import '../session/session_epoch.dart';
import 'changes.dart';
import 'query_hub.dart';

export 'changes.dart';

/// How a write ended.
@immutable
sealed class Outcome<T> {
  const Outcome();
}

final class Done<T> extends Outcome<T> {
  const Done(this.data);
  final T data;
}

/// The write is not done, or nobody knows (no answer came).
final class Refused<T> extends Outcome<T> implements Exception {
  const Refused({this.words, this.status, this.code, this.field});

  factory Refused._of(Object error, {required bool busyWords}) => switch (error) {
    ServerMessage(isExpectedRefusal: true, :final text, :final status, :final code, :final field) => Refused(
      words: text,
      status: status,
      code: code,
      field: field,
    ),
    ServerMessage(:final text, :final status, code: 'unavailable') when busyWords => Refused(
      words: text,
      status: status,
      code: 'unavailable',
    ),
    ServerMessage(:final status, :final code) => Refused(status: status, code: code),
    UnexpectedAnswer(:final status) => Refused(status: status),
    _ => const Refused(),
  };

  /// The server's own words for a refusal made on purpose, and with `busyWords` of [write] also for a server that is
  /// busy. Null for any other failure: show the screen's general line.
  final String? words;

  final int? status;

  /// The contract's stable error code.
  final String? code;

  /// The path of the schedule field that is wrong, on a schedule's refusal.
  final String? field;

  @override
  String toString() => 'Refused($status, $code)';
}

/// The session changed meanwhile. Show nothing and change nothing.
final class Dropped<T> extends Outcome<T> {
  const Dropped();
}

/// Sends one write. It never throws for what the server or the connection does.
///
/// [after] brings the queries up to date: `put(data)` when the answer holds their new content, `reread()` otherwise. It
/// is called with the data when the write is done, and with null when it is refused, because a refusal often means that
/// the screen was out of date. It is not called when the session changed.
///
/// [shown] holds the changes on screen for this write ([Changes.lay]). They wait for their turn, stay until the queries
/// have caught up, and go when the write is refused.
///
/// With [busyWords], a server that is busy for a moment (`unavailable`) speaks for itself too: `Refused.words` has its
/// words. The writes of tasks (not the delete), members, invites, tokens, agent limits and devices do this.
Future<Outcome<T>> write<T>(
  Ref ref,
  Future<T> Function(HomeganizrApi api) send, {
  required void Function(T? data) after,
  List<LaidChange<Object>> shown = const [],
  bool busyWords = false,
}) async {
  // The provider may have no listener: it stays until the answer.
  final link = ref.keepAlive();
  final sameSession = ref.read(sessionEpochProvider).mark();
  bool isDropped() => !ref.mounted || !sameSession();
  try {
    for (final laid in shown) {
      if (laid.turn case final turn?) await turn;
    }
    if (isDropped()) return Dropped<T>();
    final T data;
    try {
      data = await send(ref.read(apiProvider));
    } on Object catch (error) {
      if (isDropped()) return Dropped<T>();
      final expected = switch (error) {
        ServerMessage(:final isExpectedRefusal) => isExpectedRefusal,
        // The app gave the request up itself.
        NoAnswer(:final isCancelled) => isCancelled,
        _ => false,
      };
      if (!expected) reportError(error, 'write');
      for (final laid in shown) {
        laid.takeBack();
      }
      after(null);
      return Refused<T>._of(error, busyWords: busyWords);
    }
    if (isDropped()) return Dropped<T>();
    // Before `after`: what it puts in or reads is newer than this answer.
    final lastRead = ref.read(queryHubProvider).lastRead;
    for (final laid in shown) {
      laid.answered(lastRead);
    }
    after(data);
    return Done<T>(data);
  } finally {
    for (final laid in shown) {
      laid.takeBack();
    }
    link.close();
  }
}

/// [write] for a delete. "Not found" counts as done: somebody else was faster.
Future<Outcome<void>> writeDelete(
  Ref ref,
  Future<void> Function(HomeganizrApi api) send, {
  required void Function() after,
  List<LaidChange<Object>> shown = const [],
  bool busyWords = false,
}) => write<void>(
  ref,
  (api) async {
    try {
      await send(api);
    } on ServerMessage catch (error) {
      if (error.status != 404) rethrow;
    }
  },
  after: (_) => after(),
  shown: shown,
  busyWords: busyWords,
);
