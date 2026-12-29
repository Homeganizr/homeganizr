import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/query.dart';

part 'agent_tokens_query.g.dart';

/// The member's own tokens, in the server's order. It never holds the secret of one. A token runs out without a message,
/// so the list is read again whenever the window comes back to the front.
@riverpod
class AgentTokenList extends _$AgentTokenList with Query<AgentTokens> {
  @override
  Answer<AgentTokens> build() => query(rereadOn: {LiveEvent.agentTokens});

  @override
  Future<AgentTokens> read(HomeganizrApi api, CancelToken cancel) => api.agents.listAgentTokens(cancelToken: cancel);
}
