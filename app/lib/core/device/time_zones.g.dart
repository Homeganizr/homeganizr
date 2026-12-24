// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'time_zones.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(deviceTimeZones)
final deviceTimeZonesProvider = DeviceTimeZonesProvider._();

final class DeviceTimeZonesProvider
    extends
        $FunctionalProvider<DeviceTimeZones, DeviceTimeZones, DeviceTimeZones>
    with $Provider<DeviceTimeZones> {
  DeviceTimeZonesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceTimeZonesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceTimeZonesHash();

  @$internal
  @override
  $ProviderElement<DeviceTimeZones> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DeviceTimeZones create(Ref ref) {
    return deviceTimeZones(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DeviceTimeZones value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DeviceTimeZones>(value),
    );
  }
}

String _$deviceTimeZonesHash() => r'e959ae30ec4e6b4f6da91e8cd37bb064e79df7ae';
