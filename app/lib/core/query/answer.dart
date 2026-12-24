import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../api/server_message.dart';

/// What a screen knows about one thing that it reads from the server.
///
/// ```dart
/// final places = ref.watch(placesProvider);
/// if (errorView(places, language) case final error?) return CouldNotLoad(error);
/// final list = places.data;
/// if (list == null) return const Loading();
/// ```
@immutable
final class Answer<T extends Object> {
  const Answer({this.data, this.readNumber = 0, this.failure, this.failedIn, this.reading = false});

  /// The last answer. It stays while a new read is on its way, and when that read fails.
  final T? data;

  /// The number of the read that brought [data]. Reads are numbered when they start, so a lower number than
  /// `QueryHub.lastRead` at some moment means: this read started before that moment.
  final int readNumber;

  /// Why the last read failed. It stays until a read succeeds, also while the next one is on its way.
  final Object? failure;

  /// The language of the server's words in [failure].
  final Locale? failedIn;

  /// Whether a read is on its way, the pause before another try included.
  final bool reading;
}

/// What a "could not load" view shows, or null when there is none to show. The view stays while the next try is on its
/// way ([retrying]), so that its "Try again" key keeps its place and its focus.
///
/// [words] are the server's own. They are null when it gave none, or when the language has changed since: show the
/// app's general line then.
typedef ErrorView = ({String? words, bool retrying});

ErrorView? errorView(Answer<Object> answer, Locale language) {
  final failure = answer.failure;
  if (failure == null) return null;
  return (
    words: failure is ServerMessage && answer.failedIn == language ? failure.text : null,
    retrying: answer.reading,
  );
}
