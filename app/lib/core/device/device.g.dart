// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'device.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(deviceStorage)
final deviceStorageProvider = DeviceStorageProvider._();

final class DeviceStorageProvider
    extends $FunctionalProvider<DeviceStorage, DeviceStorage, DeviceStorage>
    with $Provider<DeviceStorage> {
  DeviceStorageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceStorageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceStorageHash();

  @$internal
  @override
  $ProviderElement<DeviceStorage> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DeviceStorage create(Ref ref) {
    return deviceStorage(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DeviceStorage value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DeviceStorage>(value),
    );
  }
}

String _$deviceStorageHash() => r'3eedcfe3bc311c7ddfb485a376f1653fe20e7058';

@ProviderFor(deviceTime)
final deviceTimeProvider = DeviceTimeProvider._();

final class DeviceTimeProvider
    extends $FunctionalProvider<DeviceTime, DeviceTime, DeviceTime>
    with $Provider<DeviceTime> {
  DeviceTimeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceTimeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceTimeHash();

  @$internal
  @override
  $ProviderElement<DeviceTime> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  DeviceTime create(Ref ref) {
    return deviceTime(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DeviceTime value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DeviceTime>(value),
    );
  }
}

String _$deviceTimeHash() => r'34d3e98334af02c5461da17b714db29756611357';

/// Loads the page again, with the app that the server has now. Null on a device that cannot.

@ProviderFor(reloadPage)
final reloadPageProvider = ReloadPageProvider._();

/// Loads the page again, with the app that the server has now. Null on a device that cannot.

final class ReloadPageProvider
    extends
        $FunctionalProvider<
          void Function()?,
          void Function()?,
          void Function()?
        >
    with $Provider<void Function()?> {
  /// Loads the page again, with the app that the server has now. Null on a device that cannot.
  ReloadPageProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reloadPageProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reloadPageHash();

  @$internal
  @override
  $ProviderElement<void Function()?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  void Function()? create(Ref ref) {
    return reloadPage(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(void Function()? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<void Function()?>(value),
    );
  }
}

String _$reloadPageHash() => r'37d0b3456d1bbe4999ce7bc71ab41a1d4ef90e3d';

/// What the route that the app opens on carried before a reload. Flutter gives the router the address only: without this,
/// the `extra` of the route would be lost.

@ProviderFor(openedWith)
final openedWithProvider = OpenedWithProvider._();

/// What the route that the app opens on carried before a reload. Flutter gives the router the address only: without this,
/// the `extra` of the route would be lost.

final class OpenedWithProvider
    extends $FunctionalProvider<Object?, Object?, Object?>
    with $Provider<Object?> {
  /// What the route that the app opens on carried before a reload. Flutter gives the router the address only: without this,
  /// the `extra` of the route would be lost.
  OpenedWithProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'openedWithProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$openedWithHash();

  @$internal
  @override
  $ProviderElement<Object?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Object? create(Ref ref) {
    return openedWith(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Object? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Object?>(value),
    );
  }
}

String _$openedWithHash() => r'a40c84c3d1c0f61fd1d9775ea802017e9815f4f8';

@ProviderFor(zoneOffset)
final zoneOffsetProvider = ZoneOffsetProvider._();

final class ZoneOffsetProvider
    extends $FunctionalProvider<ZoneOffset, ZoneOffset, ZoneOffset>
    with $Provider<ZoneOffset> {
  ZoneOffsetProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'zoneOffsetProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$zoneOffsetHash();

  @$internal
  @override
  $ProviderElement<ZoneOffset> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ZoneOffset create(Ref ref) {
    return zoneOffset(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ZoneOffset value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ZoneOffset>(value),
    );
  }
}

String _$zoneOffsetHash() => r'b91dbad4fa8badf366fdcda6fc800360155c6133';
