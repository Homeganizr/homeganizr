// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'items_queries.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The items of one place. Every read starts from the first page and follows the cursors, so that a change anywhere in
/// the list is taken in. It reads the pages that were asked for, and on to the marked item when there is one.

@ProviderFor(PlaceItems)
final placeItemsProvider = PlaceItemsFamily._();

/// The items of one place. Every read starts from the first page and follows the cursors, so that a change anywhere in
/// the list is taken in. It reads the pages that were asked for, and on to the marked item when there is one.
final class PlaceItemsProvider
    extends $NotifierProvider<PlaceItems, Answer<ItemsOfPlace>> {
  /// The items of one place. Every read starts from the first page and follows the cursors, so that a change anywhere in
  /// the list is taken in. It reads the pages that were asked for, and on to the marked item when there is one.
  PlaceItemsProvider._({
    required PlaceItemsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'placeItemsProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$placeItemsHash();

  @override
  String toString() {
    return r'placeItemsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PlaceItems create() => PlaceItems();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<ItemsOfPlace> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<ItemsOfPlace>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PlaceItemsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$placeItemsHash() => r'514ba0b403b42665a295dc839cd57d6ae5bca791';

/// The items of one place. Every read starts from the first page and follows the cursors, so that a change anywhere in
/// the list is taken in. It reads the pages that were asked for, and on to the marked item when there is one.

final class PlaceItemsFamily extends $Family
    with
        $ClassFamilyOverride<
          PlaceItems,
          Answer<ItemsOfPlace>,
          Answer<ItemsOfPlace>,
          Answer<ItemsOfPlace>,
          String
        > {
  PlaceItemsFamily._()
    : super(
        retry: null,
        name: r'placeItemsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// The items of one place. Every read starts from the first page and follows the cursors, so that a change anywhere in
  /// the list is taken in. It reads the pages that were asked for, and on to the marked item when there is one.

  PlaceItemsProvider call(String placeId) =>
      PlaceItemsProvider._(argument: placeId, from: this);

  @override
  String toString() => r'placeItemsProvider';
}

/// The items of one place. Every read starts from the first page and follows the cursors, so that a change anywhere in
/// the list is taken in. It reads the pages that were asked for, and on to the marked item when there is one.

abstract class _$PlaceItems extends $Notifier<Answer<ItemsOfPlace>> {
  late final _$args = ref.$arg as String;
  String get placeId => _$args;

  Answer<ItemsOfPlace> build(String placeId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<ItemsOfPlace>, Answer<ItemsOfPlace>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<ItemsOfPlace>, Answer<ItemsOfPlace>>,
              Answer<ItemsOfPlace>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// One item with its notes: what the item form shows.

@ProviderFor(OneItem)
final oneItemProvider = OneItemFamily._();

/// One item with its notes: what the item form shows.
final class OneItemProvider extends $NotifierProvider<OneItem, Answer<Item>> {
  /// One item with its notes: what the item form shows.
  OneItemProvider._({
    required OneItemFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'oneItemProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$oneItemHash();

  @override
  String toString() {
    return r'oneItemProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  OneItem create() => OneItem();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<Item> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<Item>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is OneItemProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$oneItemHash() => r'9cae5e15281cf43f9e68d60a5ed4ccd6c482b4a5';

/// One item with its notes: what the item form shows.

final class OneItemFamily extends $Family
    with
        $ClassFamilyOverride<
          OneItem,
          Answer<Item>,
          Answer<Item>,
          Answer<Item>,
          String
        > {
  OneItemFamily._()
    : super(
        retry: null,
        name: r'oneItemProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// One item with its notes: what the item form shows.

  OneItemProvider call(String itemId) =>
      OneItemProvider._(argument: itemId, from: this);

  @override
  String toString() => r'oneItemProvider';
}

/// One item with its notes: what the item form shows.

abstract class _$OneItem extends $Notifier<Answer<Item>> {
  late final _$args = ref.$arg as String;
  String get itemId => _$args;

  Answer<Item> build(String itemId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<Item>, Answer<Item>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<Item>, Answer<Item>>,
              Answer<Item>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// What expires in the next 7 days and what has expired, anywhere in the home. It depends on the household's day.

@ProviderFor(ItemsExpiring)
final itemsExpiringProvider = ItemsExpiringProvider._();

/// What expires in the next 7 days and what has expired, anywhere in the home. It depends on the household's day.
final class ItemsExpiringProvider
    extends $NotifierProvider<ItemsExpiring, Answer<ExpiringItems>> {
  /// What expires in the next 7 days and what has expired, anywhere in the home. It depends on the household's day.
  ItemsExpiringProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'itemsExpiringProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$itemsExpiringHash();

  @$internal
  @override
  ItemsExpiring create() => ItemsExpiring();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<ExpiringItems> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<ExpiringItems>>(value),
    );
  }
}

String _$itemsExpiringHash() => r'fbb7353dad2f48ab224765dbddc4c74bdb0b67e0';

/// What expires in the next 7 days and what has expired, anywhere in the home. It depends on the household's day.

abstract class _$ItemsExpiring extends $Notifier<Answer<ExpiringItems>> {
  Answer<ExpiringItems> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<ExpiringItems>, Answer<ExpiringItems>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<ExpiringItems>, Answer<ExpiringItems>>,
              Answer<ExpiringItems>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// What there is less of than the household likes to keep.

@ProviderFor(ItemsLow)
final itemsLowProvider = ItemsLowProvider._();

/// What there is less of than the household likes to keep.
final class ItemsLowProvider
    extends $NotifierProvider<ItemsLow, Answer<LowItems>> {
  /// What there is less of than the household likes to keep.
  ItemsLowProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'itemsLowProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$itemsLowHash();

  @$internal
  @override
  ItemsLow create() => ItemsLow();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<LowItems> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<LowItems>>(value),
    );
  }
}

String _$itemsLowHash() => r'860e5e38d054b24018b64e73a9b0c910e8783ae3';

/// What there is less of than the household likes to keep.

abstract class _$ItemsLow extends $Notifier<Answer<LowItems>> {
  Answer<LowItems> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<LowItems>, Answer<LowItems>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<LowItems>, Answer<LowItems>>,
              Answer<LowItems>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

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
