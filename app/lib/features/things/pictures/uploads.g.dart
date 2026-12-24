// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'uploads.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(uploads)
final uploadsProvider = UploadsProvider._();

final class UploadsProvider
    extends $FunctionalProvider<Uploads, Uploads, Uploads>
    with $Provider<Uploads> {
  UploadsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'uploadsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$uploadsHash();

  @$internal
  @override
  $ProviderElement<Uploads> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Uploads create(Ref ref) {
    return uploads(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Uploads value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Uploads>(value),
    );
  }
}

String _$uploadsHash() => r'3e74388bd36bb71bc3313b641557704aa67c0e59';
