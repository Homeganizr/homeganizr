// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'places.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The places of the household as a tree. Read only: the Things screens add the writes.

@ProviderFor(HouseholdPlaces)
final householdPlacesProvider = HouseholdPlacesProvider._();

/// The places of the household as a tree. Read only: the Things screens add the writes.
final class HouseholdPlacesProvider
    extends $NotifierProvider<HouseholdPlaces, Answer<PlaceTree>> {
  /// The places of the household as a tree. Read only: the Things screens add the writes.
  HouseholdPlacesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'householdPlacesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$householdPlacesHash();

  @$internal
  @override
  HouseholdPlaces create() => HouseholdPlaces();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<PlaceTree> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<PlaceTree>>(value),
    );
  }
}

String _$householdPlacesHash() => r'b750abaad0cfbb49964adbe501de50c83afd5c52';

/// The places of the household as a tree. Read only: the Things screens add the writes.

abstract class _$HouseholdPlaces extends $Notifier<Answer<PlaceTree>> {
  Answer<PlaceTree> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<PlaceTree>, Answer<PlaceTree>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<PlaceTree>, Answer<PlaceTree>>,
              Answer<PlaceTree>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
