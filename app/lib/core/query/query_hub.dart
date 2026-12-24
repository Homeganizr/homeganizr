import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../live/live_event.dart';
import '../server/server_origin.dart';

part 'query_hub.g.dart';

/// A query as the hub sees it.
abstract interface class QueryEntry {
  Set<LiveEvent> get rereadOn;
  bool get needsSession;
  bool get followsLanguage;

  /// The server refused the first read, and there is nothing to show besides.
  bool get refused;

  /// What it holds is out of date. It reads again now if it is on screen, and otherwise when it is next shown. A read on
  /// its way is given up, because it can be older than the change.
  void outdated();

  /// The window came back to the front.
  void shown();

  /// The session ended: forget everything.
  void drop();
}

/// Tells the queries when to read again and when to forget. It holds no answer itself.
class QueryHub {
  final _entries = <QueryEntry>{};
  int _reads = 0;
  bool _signedIn = false;

  /// Whether a query that needs a session may read.
  bool get signedIn => _signedIn;

  /// The number of the last read that started. Note it when a write is answered: an [Answer] with this number or a
  /// lower one comes from a read that started before.
  int get lastRead => _reads;

  int startRead() => _reads += 1;

  void add(QueryEntry entry) => _entries.add(entry);

  void remove(QueryEntry entry) => _entries.remove(entry);

  void event(LiveEvent event) => _each((entry) => entry.rereadOn.contains(event), (entry) => entry.outdated());

  /// The live connection is there, so everything may have changed meanwhile. The first connection leaves a read that the
  /// server refused as it is: the same question gets the same refusal.
  void connected({required bool first}) => _each((entry) => !(first && entry.refused), (entry) => entry.outdated());

  /// The language or the time format changed: read again what holds sentences that the server made.
  void languageChanged() => _each((entry) => entry.followsLanguage, (entry) => entry.outdated());

  void windowShown() => _each((entry) => true, (entry) => entry.shown());

  void sessionStarted() {
    _signedIn = true;
    _each((entry) => entry.needsSession, (entry) => entry.outdated());
  }

  void sessionEnded() {
    _signedIn = false;
    _each((entry) => entry.needsSession, (entry) => entry.drop());
  }

  void _each(bool Function(QueryEntry) which, void Function(QueryEntry) work) =>
      _entries.where(which).toList().forEach(work);
}

@Riverpod(keepAlive: true)
QueryHub queryHub(Ref ref) {
  // What another server said is not read again: it is gone.
  ref.watch(serverOriginProvider);
  return QueryHub();
}
