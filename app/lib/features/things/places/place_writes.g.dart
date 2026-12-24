// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'place_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(placeWrites)
final placeWritesProvider = PlaceWritesProvider._();

final class PlaceWritesProvider
    extends $FunctionalProvider<PlaceWrites, PlaceWrites, PlaceWrites>
    with $Provider<PlaceWrites> {
  PlaceWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'placeWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$placeWritesHash();

  @$internal
  @override
  $ProviderElement<PlaceWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PlaceWrites create(Ref ref) {
    return placeWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PlaceWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PlaceWrites>(value),
    );
  }
}

String _$placeWritesHash() => r'b2fec2de6e17626dd916f294b176902321d64839';

/// The orders and names that are on screen before the server has answered. Lay them over `householdPlacesProvider`.

@ProviderFor(PlaceChanges)
final placeChangesProvider = PlaceChangesProvider._();

/// The orders and names that are on screen before the server has answered. Lay them over `householdPlacesProvider`.
final class PlaceChangesProvider
    extends $NotifierProvider<PlaceChanges, List<LaidChange<PlaceTree>>> {
  /// The orders and names that are on screen before the server has answered. Lay them over `householdPlacesProvider`.
  PlaceChangesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'placeChangesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$placeChangesHash();

  @$internal
  @override
  PlaceChanges create() => PlaceChanges();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LaidChange<PlaceTree>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LaidChange<PlaceTree>>>(value),
    );
  }
}

String _$placeChangesHash() => r'889de344940fb72d95031a39127421fa3204b226';

/// The orders and names that are on screen before the server has answered. Lay them over `householdPlacesProvider`.

abstract class _$PlaceChanges extends $Notifier<List<LaidChange<PlaceTree>>> {
  List<LaidChange<PlaceTree>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<List<LaidChange<PlaceTree>>, List<LaidChange<PlaceTree>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                List<LaidChange<PlaceTree>>,
                List<LaidChange<PlaceTree>>
              >,
              List<LaidChange<PlaceTree>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
