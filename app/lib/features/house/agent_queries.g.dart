// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_queries.dart';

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

String _$agentLimitsStateHash() => r'425f37f1782bf2d4546bbed59dd31e1396357580';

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

/// The member's own tokens, in the server's order. It never holds the secret of one. A token runs out without a message,
/// so the list is read again whenever the window comes back to the front.

@ProviderFor(AgentTokenList)
final agentTokenListProvider = AgentTokenListProvider._();

/// The member's own tokens, in the server's order. It never holds the secret of one. A token runs out without a message,
/// so the list is read again whenever the window comes back to the front.
final class AgentTokenListProvider
    extends $NotifierProvider<AgentTokenList, Answer<AgentTokens>> {
  /// The member's own tokens, in the server's order. It never holds the secret of one. A token runs out without a message,
  /// so the list is read again whenever the window comes back to the front.
  AgentTokenListProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'agentTokenListProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$agentTokenListHash();

  @$internal
  @override
  AgentTokenList create() => AgentTokenList();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<AgentTokens> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<AgentTokens>>(value),
    );
  }
}

String _$agentTokenListHash() => r'38b479eb5ca5b75c6e07e490f57c7e54c5dfd679';

/// The member's own tokens, in the server's order. It never holds the secret of one. A token runs out without a message,
/// so the list is read again whenever the window comes back to the front.

abstract class _$AgentTokenList extends $Notifier<Answer<AgentTokens>> {
  Answer<AgentTokens> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<AgentTokens>, Answer<AgentTokens>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<AgentTokens>, Answer<AgentTokens>>,
              Answer<AgentTokens>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
