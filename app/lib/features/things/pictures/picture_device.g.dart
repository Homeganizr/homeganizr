// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'picture_device.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(pictureDevice)
final pictureDeviceProvider = PictureDeviceProvider._();

final class PictureDeviceProvider
    extends $FunctionalProvider<PictureDevice, PictureDevice, PictureDevice>
    with $Provider<PictureDevice> {
  PictureDeviceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pictureDeviceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pictureDeviceHash();

  @$internal
  @override
  $ProviderElement<PictureDevice> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PictureDevice create(Ref ref) {
    return pictureDevice(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PictureDevice value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PictureDevice>(value),
    );
  }
}

String _$pictureDeviceHash() => r'a6d4f4f2c00306a5dcf69b31adad84e49aeaf046';
