import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api/gen/homeganizr_api.dart';
import '../query/query.dart';

part 'agent_limits.g.dart';

/// What the household lets agents do, with the list of all the tools.
///
/// The server numbers each state. A state older than the one held never replaces it, whether a read or the answer to a
/// save brings it.
@riverpod
class AgentLimitsState extends _$AgentLimitsState with Query<AgentSettings> {
  @override
  Answer<AgentSettings> build() => query(rereadOn: {LiveEvent.agentSettings}, staleAfter: const Duration(minutes: 1));

  @override
  Future<AgentSettings> read(HomeganizrApi api, CancelToken cancel) async =>
      _newest(await api.agents.getAgentSettings(cancelToken: cancel));

  @override
  void put(AgentSettings data, {bool then = true}) => super.put(_newest(data), then: then);

  AgentSettings _newest(AgentSettings incoming) => switch (state.data) {
    final held? when held.version > incoming.version => held,
    _ => incoming,
  };
}
