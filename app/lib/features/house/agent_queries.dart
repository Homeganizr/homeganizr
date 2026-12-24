import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/gen/app_localizations.dart';
import '../../core/query/query.dart';

part 'agent_queries.g.dart';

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

/// The member's own tokens, in the server's order. It never holds the secret of one. A token runs out without a message,
/// so the list is read again whenever the window comes back to the front.
@riverpod
class AgentTokenList extends _$AgentTokenList with Query<AgentTokens> {
  @override
  Answer<AgentTokens> build() => query(rereadOn: {LiveEvent.agentTokens});

  @override
  Future<AgentTokens> read(HomeganizrApi api, CancelToken cancel) => api.agents.listAgentTokens(cancelToken: cancel);
}

/// The tools in their groups, in the order of the screen. A group without a tool is left out, and so is a tool of a group
/// that this build does not know.
List<({String id, String name, List<AgentTool> tools})> toolGroups(AppLocalizations texts, List<AgentTool> tools) => [
  for (final (group, name) in [
    (AgentToolGroup.reading, texts.agentsGroupsReading),
    (AgentToolGroup.tasks, texts.agentsGroupsTasks),
    (AgentToolGroup.things, texts.agentsGroupsThings),
    (AgentToolGroup.you, texts.agentsGroupsYou),
  ])
    if (tools.where((tool) => tool.group == group).toList() case final inGroup when inGroup.isNotEmpty)
      (id: group.toJson(), name: name, tools: inGroup),
];
