// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_tokens_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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
