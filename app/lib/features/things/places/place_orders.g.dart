// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'place_orders.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The new orders of places, on their way to the server. A new order is on screen at once. It is sent when the member
/// has stopped moving places for [quiet], so that a held arrow key is one request. One request at a time: the moves made
/// meanwhile become one next request.
///
/// The queue belongs to the session and not to a screen. The state is why the last order was not saved, until the next
/// move.

@ProviderFor(PlaceOrders)
final placeOrdersProvider = PlaceOrdersProvider._();

/// The new orders of places, on their way to the server. A new order is on screen at once. It is sent when the member
/// has stopped moving places for [quiet], so that a held arrow key is one request. One request at a time: the moves made
/// meanwhile become one next request.
///
/// The queue belongs to the session and not to a screen. The state is why the last order was not saved, until the next
/// move.
final class PlaceOrdersProvider
    extends $NotifierProvider<PlaceOrders, OrderProblem?> {
  /// The new orders of places, on their way to the server. A new order is on screen at once. It is sent when the member
  /// has stopped moving places for [quiet], so that a held arrow key is one request. One request at a time: the moves made
  /// meanwhile become one next request.
  ///
  /// The queue belongs to the session and not to a screen. The state is why the last order was not saved, until the next
  /// move.
  PlaceOrdersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'placeOrdersProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$placeOrdersHash();

  @$internal
  @override
  PlaceOrders create() => PlaceOrders();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(OrderProblem? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<OrderProblem?>(value),
    );
  }
}

String _$placeOrdersHash() => r'91d01eeac823497af8b080c38ac108a7d8c30764';

/// The new orders of places, on their way to the server. A new order is on screen at once. It is sent when the member
/// has stopped moving places for [quiet], so that a held arrow key is one request. One request at a time: the moves made
/// meanwhile become one next request.
///
/// The queue belongs to the session and not to a screen. The state is why the last order was not saved, until the next
/// move.

abstract class _$PlaceOrders extends $Notifier<OrderProblem?> {
  OrderProblem? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<OrderProblem?, OrderProblem?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<OrderProblem?, OrderProblem?>,
              OrderProblem?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
