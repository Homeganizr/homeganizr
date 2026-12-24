// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'devices_writes.dart';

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
        isAutoDispose: true,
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

String _$deviceWritesHash() => r'af3bd838eb5ca33e1e96e473350353a68b3869e8';
