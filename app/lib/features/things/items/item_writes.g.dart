// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'item_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(itemWrites)
final itemWritesProvider = ItemWritesProvider._();

final class ItemWritesProvider
    extends $FunctionalProvider<ItemWrites, ItemWrites, ItemWrites>
    with $Provider<ItemWrites> {
  ItemWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'itemWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$itemWritesHash();

  @$internal
  @override
  $ProviderElement<ItemWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ItemWrites create(Ref ref) {
    return itemWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ItemWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ItemWrites>(value),
    );
  }
}

String _$itemWritesHash() => r'0dc4c4ab23c140000ebbe104339a097c49ff98ce';
