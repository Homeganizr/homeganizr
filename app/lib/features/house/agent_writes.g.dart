// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'agent_writes.dart';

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

@ProviderFor(agentWrites)
final agentWritesProvider = AgentWritesProvider._();

final class AgentWritesProvider
    extends $FunctionalProvider<AgentWrites, AgentWrites, AgentWrites>
    with $Provider<AgentWrites> {
  AgentWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'agentWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$agentWritesHash();

  @$internal
  @override
  $ProviderElement<AgentWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AgentWrites create(Ref ref) {
    return agentWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AgentWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AgentWrites>(value),
    );
  }
}

String _$agentWritesHash() => r'ccbe8aa60f110ea27b3032fe67f718fd09fd2906';
