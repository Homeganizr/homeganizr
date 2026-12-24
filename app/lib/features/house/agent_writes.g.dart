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

String _$agentLimitChangesHash() => r'4f2e6639fce1073f03ebd6831d51011c81f8e5f2';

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
        isAutoDispose: true,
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

String _$agentWritesHash() => r'e94c40a1633f923e55f6dbc675f9a72c4e3e0351';
