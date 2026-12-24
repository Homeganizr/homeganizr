import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';
import 'agent_queries.dart';

part 'agent_writes.g.dart';

/// The changes of the switches that wait for their answer.
@Riverpod(keepAlive: true)
class AgentLimitChanges extends _$AgentLimitChanges with Changes<AgentSettings> {
  @override
  List<LaidChange<AgentSettings>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}

class AgentWrites {
  AgentWrites(this._ref);

  final Ref _ref;

  /// Agent access for the whole household.
  Future<Outcome<AgentSettings>> switchAccess({required bool on}) => _saveLimits(
    UpdateAgentSettingsRequest(enabled: on),
    key: #access,
    shown: (limits) => limits.copyWith(enabled: on),
  );

  /// One tool. Only that tool is sent, and the server changes nothing else, so two windows never undo each other.
  Future<Outcome<AgentSettings>> switchTool(String tool, {required bool on}) => _saveLimits(
    on
        ? UpdateAgentSettingsRequest(switchOn: [AgentToolName(tool)])
        : UpdateAgentSettingsRequest(switchOff: [AgentToolName(tool)]),
    key: tool,
    shown: (limits) => limits.copyWith(
      disabledTools: [
        for (final off in limits.disabledTools)
          if (off.value != tool) off,
        if (!on) AgentToolName(tool),
      ],
    ),
  );

  Future<Outcome<AgentSettings>> _saveLimits(
    UpdateAgentSettingsRequest change, {
    required Object key,
    required AgentSettings Function(AgentSettings limits) shown,
  }) => write(
    _ref,
    (api) => api.agents.updateAgentSettings(body: change),
    after: (saved) {
      final limits = _ref.read(agentLimitsStateProvider.notifier);
      saved == null ? limits.reread() : limits.put(saved);
    },
    shown: [_ref.read(agentLimitChangesProvider.notifier).lay(key, shown)],
    busyWords: true,
  );

  /// Creates a token. The outcome holds its secret, which the server never gives again: hand it to the widget that
  /// shows it and to nothing else, and never turn the outcome's data or [request] into text.
  Future<Outcome<CreatedAgentToken>> create(CreateAgentTokenRequest request) =>
      write(_ref, (api) => api.agents.createAgentToken(body: request), after: (_) => _rereadTokens(), busyWords: true);

  /// A token that has gone already counts as revoked.
  Future<Outcome<void>> revoke(String id) =>
      writeDelete(_ref, (api) => api.agents.revokeAgentToken(agentTokenId: id), after: _rereadTokens, busyWords: true);

  void _rereadTokens() => _ref.read(agentTokenListProvider.notifier).reread();
}

@Riverpod(keepAlive: true)
AgentWrites agentWrites(Ref ref) => AgentWrites(ref);
