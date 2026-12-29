// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_limits.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What the household lets agents do, with the list of all the tools.
///
/// The server numbers each state. A state older than the one held never replaces it, whether a read or the answer to a
/// save brings it.

@ProviderFor(AgentLimitsState)
final agentLimitsStateProvider = AgentLimitsStateProvider._();

/// What the household lets agents do, with the list of all the tools.
///
/// The server numbers each state. A state older than the one held never replaces it, whether a read or the answer to a
/// save brings it.
final class AgentLimitsStateProvider
    extends $NotifierProvider<AgentLimitsState, Answer<AgentSettings>> {
  /// What the household lets agents do, with the list of all the tools.
  ///
  /// The server numbers each state. A state older than the one held never replaces it, whether a read or the answer to a
  /// save brings it.
  AgentLimitsStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'agentLimitsStateProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$agentLimitsStateHash();

  @$internal
  @override
  AgentLimitsState create() => AgentLimitsState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<AgentSettings> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<AgentSettings>>(value),
    );
  }
}

String _$agentLimitsStateHash() => r'67cfa2df6cd5d67de7ac349114c720fefc68ea6b';

/// What the household lets agents do, with the list of all the tools.
///
/// The server numbers each state. A state older than the one held never replaces it, whether a read or the answer to a
/// save brings it.

abstract class _$AgentLimitsState extends $Notifier<Answer<AgentSettings>> {
  Answer<AgentSettings> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<AgentSettings>, Answer<AgentSettings>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<AgentSettings>, Answer<AgentSettings>>,
              Answer<AgentSettings>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
