import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'agent_connections_query.g.dart';

/// The assistants that the member let in, in the server's order. An assistant is let in on a page of the server, and the
/// message about tokens says so too. "Last used" moves without a message, so the list is also read each time the window
/// comes back to the front.
@riverpod
class AgentConnectionList extends _$AgentConnectionList with Query<AgentConnections> {
  @override
  Answer<AgentConnections> build() => query(rereadOn: {LiveEvent.agentTokens});

  @override
  Future<AgentConnections> read(HomeganizrApi api, CancelToken cancel) =>
      api.agents.listAgentConnections(cancelToken: cancel);
}
