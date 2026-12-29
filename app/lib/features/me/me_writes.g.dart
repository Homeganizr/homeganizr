// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'me_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(meWrites)
final meWritesProvider = MeWritesProvider._();

final class MeWritesProvider
    extends $FunctionalProvider<MeWrites, MeWrites, MeWrites>
    with $Provider<MeWrites> {
  MeWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'meWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$meWritesHash();

  @$internal
  @override
  $ProviderElement<MeWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  MeWrites create(Ref ref) {
    return meWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MeWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MeWrites>(value),
    );
  }
}

String _$meWritesHash() => r'4957e41ef7ccb3e56f96c3d7ee43ace285dc2730';
