// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'connection_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(connectionWrites)
final connectionWritesProvider = ConnectionWritesProvider._();

final class ConnectionWritesProvider
    extends
        $FunctionalProvider<
          ConnectionWrites,
          ConnectionWrites,
          ConnectionWrites
        >
    with $Provider<ConnectionWrites> {
  ConnectionWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'connectionWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$connectionWritesHash();

  @$internal
  @override
  $ProviderElement<ConnectionWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ConnectionWrites create(Ref ref) {
    return connectionWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ConnectionWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ConnectionWrites>(value),
    );
  }
}

String _$connectionWritesHash() => r'a3363dca60bfc4d5af1008c8392315781416a586';
