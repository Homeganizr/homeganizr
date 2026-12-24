import 'package:flutter/painting.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/live/live_event.dart';
import '../../../core/query/query_hub.dart';

part 'session_end.g.dart';

/// Empties Flutter's image cache when the session ends or changes member: the pictures of a home may not be there for
/// whoever comes next. What shows a picture reads this once.
@Riverpod(keepAlive: true)
void pictureCache(Ref ref) => atSessionEnd(ref, () {
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
});

/// Runs [work] at once when a session ends, before anything else can use what it left. The session tells the queries in
/// the same way.
void atSessionEnd(Ref ref, void Function() work) {
  final entry = _SessionEnd(work);
  final hub = ref.read(queryHubProvider)..add(entry);
  ref.onDispose(() => hub.remove(entry));
}

class _SessionEnd implements QueryEntry {
  _SessionEnd(this._work);
  final void Function() _work;

  @override
  void drop() => _work();

  @override
  bool get needsSession => true;

  @override
  Set<LiveEvent> get rereadOn => const {};
  @override
  bool get followsLanguage => false;
  @override
  bool get refused => false;
  @override
  void outdated() {}
  @override
  void shown() {}
}
