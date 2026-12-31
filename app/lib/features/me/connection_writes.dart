import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/query/write.dart';
import 'agent_connections_query.dart';

part 'connection_writes.g.dart';

@Riverpod(keepAlive: true)
ConnectionWrites connectionWrites(Ref ref) => ConnectionWrites(ref);

/// What a member does with their connected assistants.
class ConnectionWrites {
  ConnectionWrites(this._ref);
  final Ref _ref;

  /// A connection that has gone already counts as ended.
  Future<Outcome<void>> end(String id) => writeDelete(
    _ref,
    (api) => api.agents.endAgentConnection(agentConnectionId: id),
    after: () => _ref.read(agentConnectionListProvider.notifier).reread(),
    busyWords: true,
  );
}
