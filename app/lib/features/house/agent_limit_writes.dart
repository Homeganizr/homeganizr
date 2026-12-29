import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/agent_limits.dart';
import '../../core/query/write.dart';
import '../../core/session/session.dart';

part 'agent_limit_writes.g.dart';

/// The changes of the switches that wait for their answer.
@Riverpod(keepAlive: true)
class AgentLimitChanges extends _$AgentLimitChanges with Changes<AgentSettings> {
  @override
  List<LaidChange<AgentSettings>> build() {
    ref.watch(sessionNumberProvider);
    return const [];
  }
}

class AgentLimitWrites {
  AgentLimitWrites(this._ref);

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
}

@Riverpod(keepAlive: true)
AgentLimitWrites agentLimitWrites(Ref ref) => AgentLimitWrites(ref);
