// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'way_back.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(savedDay)
final savedDayProvider = SavedDayProvider._();

final class SavedDayProvider
    extends $FunctionalProvider<SavedDay, SavedDay, SavedDay>
    with $Provider<SavedDay> {
  SavedDayProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'savedDayProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$savedDayHash();

  @$internal
  @override
  $ProviderElement<SavedDay> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SavedDay create(Ref ref) {
    return savedDay(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SavedDay value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SavedDay>(value),
    );
  }
}

String _$savedDayHash() => r'6c890ffeb1d595e79171fd309c9cbc4dceaeb26f';
