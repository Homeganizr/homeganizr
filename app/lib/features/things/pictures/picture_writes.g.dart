// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'picture_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(pictureWrites)
final pictureWritesProvider = PictureWritesProvider._();

final class PictureWritesProvider
    extends $FunctionalProvider<PictureWrites, PictureWrites, PictureWrites>
    with $Provider<PictureWrites> {
  PictureWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pictureWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pictureWritesHash();

  @$internal
  @override
  $ProviderElement<PictureWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PictureWrites create(Ref ref) {
    return pictureWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PictureWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PictureWrites>(value),
    );
  }
}

String _$pictureWritesHash() => r'b8d86a6d167e00d1f560d143b4f1e172cbe779f0';
