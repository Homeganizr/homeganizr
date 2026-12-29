// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_limit_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The changes of the switches that wait for their answer.

@ProviderFor(AgentLimitChanges)
final agentLimitChangesProvider = AgentLimitChangesProvider._();

/// The changes of the switches that wait for their answer.
final class AgentLimitChangesProvider
    extends
        $NotifierProvider<AgentLimitChanges, List<LaidChange<AgentSettings>>> {
  /// The changes of the switches that wait for their answer.
  AgentLimitChangesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'agentLimitChangesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$agentLimitChangesHash();

  @$internal
  @override
  AgentLimitChanges create() => AgentLimitChanges();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LaidChange<AgentSettings>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LaidChange<AgentSettings>>>(
        value,
      ),
    );
  }
}

String _$agentLimitChangesHash() => r'2f4157a368e5231dd8aa8fda1c926c5c36bc38aa';

/// The changes of the switches that wait for their answer.

abstract class _$AgentLimitChanges
    extends $Notifier<List<LaidChange<AgentSettings>>> {
  List<LaidChange<AgentSettings>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              List<LaidChange<AgentSettings>>,
              List<LaidChange<AgentSettings>>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                List<LaidChange<AgentSettings>>,
                List<LaidChange<AgentSettings>>
              >,
              List<LaidChange<AgentSettings>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(agentLimitWrites)
final agentLimitWritesProvider = AgentLimitWritesProvider._();

final class AgentLimitWritesProvider
    extends
        $FunctionalProvider<
          AgentLimitWrites,
          AgentLimitWrites,
          AgentLimitWrites
        >
    with $Provider<AgentLimitWrites> {
  AgentLimitWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'agentLimitWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$agentLimitWritesHash();

  @$internal
  @override
  $ProviderElement<AgentLimitWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AgentLimitWrites create(Ref ref) {
    return agentLimitWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AgentLimitWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AgentLimitWrites>(value),
    );
  }
}

String _$agentLimitWritesHash() => r'355c2f43ef82a59adcd47830974a4347453cecb2';
