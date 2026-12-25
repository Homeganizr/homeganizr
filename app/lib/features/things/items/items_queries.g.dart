// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'items_queries.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The items of one place, by name. A read goes on to the marked item when it is further down than what is shown.

@ProviderFor(PlaceItems)
final placeItemsProvider = PlaceItemsFamily._();

/// The items of one place, by name. A read goes on to the marked item when it is further down than what is shown.
final class PlaceItemsProvider
    extends $NotifierProvider<PlaceItems, Answer<Pages<ItemRow>>> {
  /// The items of one place, by name. A read goes on to the marked item when it is further down than what is shown.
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
  Override overrideWithValue(Answer<Pages<ItemRow>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<Pages<ItemRow>>>(value),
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

String _$placeItemsHash() => r'44613131f7a9941fce5bb0555ef56d0ee43c9e29';

/// The items of one place, by name. A read goes on to the marked item when it is further down than what is shown.

final class PlaceItemsFamily extends $Family
    with
        $ClassFamilyOverride<
          PlaceItems,
          Answer<Pages<ItemRow>>,
          Answer<Pages<ItemRow>>,
          Answer<Pages<ItemRow>>,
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

  /// The items of one place, by name. A read goes on to the marked item when it is further down than what is shown.

  PlaceItemsProvider call(String placeId) =>
      PlaceItemsProvider._(argument: placeId, from: this);

  @override
  String toString() => r'placeItemsProvider';
}

/// The items of one place, by name. A read goes on to the marked item when it is further down than what is shown.

abstract class _$PlaceItems extends $Notifier<Answer<Pages<ItemRow>>> {
  late final _$args = ref.$arg as String;
  String get placeId => _$args;

  Answer<Pages<ItemRow>> build(String placeId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Answer<Pages<ItemRow>>, Answer<Pages<ItemRow>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<Pages<ItemRow>>, Answer<Pages<ItemRow>>>,
              Answer<Pages<ItemRow>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// One item with its notes and the current tasks that name it: what the item form shows. The task editor reads the items
/// that are chosen there and not saved yet.

@ProviderFor(OneItem)
final oneItemProvider = OneItemFamily._();

/// One item with its notes and the current tasks that name it: what the item form shows. The task editor reads the items
/// that are chosen there and not saved yet.
final class OneItemProvider
    extends $NotifierProvider<OneItem, Answer<ItemDetail>> {
  /// One item with its notes and the current tasks that name it: what the item form shows. The task editor reads the items
  /// that are chosen there and not saved yet.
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
  Override overrideWithValue(Answer<ItemDetail> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<ItemDetail>>(value),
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

String _$oneItemHash() => r'22ecf54c34f3f678c0bc723198c04cc7a56bcf5e';

/// One item with its notes and the current tasks that name it: what the item form shows. The task editor reads the items
/// that are chosen there and not saved yet.

final class OneItemFamily extends $Family
    with
        $ClassFamilyOverride<
          OneItem,
          Answer<ItemDetail>,
          Answer<ItemDetail>,
          Answer<ItemDetail>,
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

  /// One item with its notes and the current tasks that name it: what the item form shows. The task editor reads the items
  /// that are chosen there and not saved yet.

  OneItemProvider call(String itemId) =>
      OneItemProvider._(argument: itemId, from: this);

  @override
  String toString() => r'oneItemProvider';
}

/// One item with its notes and the current tasks that name it: what the item form shows. The task editor reads the items
/// that are chosen there and not saved yet.

abstract class _$OneItem extends $Notifier<Answer<ItemDetail>> {
  late final _$args = ref.$arg as String;
  String get itemId => _$args;

  Answer<ItemDetail> build(String itemId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<ItemDetail>, Answer<ItemDetail>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<ItemDetail>, Answer<ItemDetail>>,
              Answer<ItemDetail>,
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
