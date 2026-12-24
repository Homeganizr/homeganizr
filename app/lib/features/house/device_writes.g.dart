// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'device_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(deviceWrites)
final deviceWritesProvider = DeviceWritesProvider._();

final class DeviceWritesProvider
    extends $FunctionalProvider<DeviceWrites, DeviceWrites, DeviceWrites>
    with $Provider<DeviceWrites> {
  DeviceWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceWritesHash();

  @$internal
  @override
  $ProviderElement<DeviceWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DeviceWrites create(Ref ref) {
    return deviceWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DeviceWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DeviceWrites>(value),
    );
  }
}

String _$deviceWritesHash() => r'aa18c2ee2b15be33d4bb6064b8fead1f1b058692';
