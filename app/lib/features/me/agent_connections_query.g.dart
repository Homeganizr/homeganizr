// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_connections_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The assistants that the member let in, in the server's order. An assistant is let in on a page of the server, and the
/// message about tokens says so too. "Last used" moves without a message, so the list is also read each time the window
/// comes back to the front.

@ProviderFor(AgentConnectionList)
final agentConnectionListProvider = AgentConnectionListProvider._();

/// The assistants that the member let in, in the server's order. An assistant is let in on a page of the server, and the
/// message about tokens says so too. "Last used" moves without a message, so the list is also read each time the window
/// comes back to the front.
final class AgentConnectionListProvider
    extends $NotifierProvider<AgentConnectionList, Answer<AgentConnections>> {
  /// The assistants that the member let in, in the server's order. An assistant is let in on a page of the server, and the
  /// message about tokens says so too. "Last used" moves without a message, so the list is also read each time the window
  /// comes back to the front.
  AgentConnectionListProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'agentConnectionListProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$agentConnectionListHash();

  @$internal
  @override
  AgentConnectionList create() => AgentConnectionList();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<AgentConnections> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<AgentConnections>>(value),
    );
  }
}

String _$agentConnectionListHash() =>
    r'2677928beb7a4eb030c7205683da3ab37716d9c0';

/// The assistants that the member let in, in the server's order. An assistant is let in on a page of the server, and the
/// message about tokens says so too. "Last used" moves without a message, so the list is also read each time the window
/// comes back to the front.

abstract class _$AgentConnectionList
    extends $Notifier<Answer<AgentConnections>> {
  Answer<AgentConnections> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Answer<AgentConnections>, Answer<AgentConnections>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<AgentConnections>, Answer<AgentConnections>>,
              Answer<AgentConnections>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
