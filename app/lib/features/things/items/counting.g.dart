// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'counting.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The counts of this window that no read has caught up with, laid over the quantity of an item.
///
/// - What is **not sent yet** is an addition to what the reads bring, so the counts of others show between two presses.
/// - What is **on its way** is a whole number. A read that lands now may hold it already, and would count it twice.

@ProviderFor(ItemCounts)
final itemCountsProvider = ItemCountsProvider._();

/// The counts of this window that no read has caught up with, laid over the quantity of an item.
///
/// - What is **not sent yet** is an addition to what the reads bring, so the counts of others show between two presses.
/// - What is **on its way** is a whole number. A read that lands now may hold it already, and would count it twice.
final class ItemCountsProvider
    extends $NotifierProvider<ItemCounts, List<LaidChange<int>>> {
  /// The counts of this window that no read has caught up with, laid over the quantity of an item.
  ///
  /// - What is **not sent yet** is an addition to what the reads bring, so the counts of others show between two presses.
  /// - What is **on its way** is a whole number. A read that lands now may hold it already, and would count it twice.
  ItemCountsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'itemCountsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$itemCountsHash();

  @$internal
  @override
  ItemCounts create() => ItemCounts();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LaidChange<int>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LaidChange<int>>>(value),
    );
  }
}

String _$itemCountsHash() => r'8481455b0852d3709f5299811511e9a161661a18';

/// The counts of this window that no read has caught up with, laid over the quantity of an item.
///
/// - What is **not sent yet** is an addition to what the reads bring, so the counts of others show between two presses.
/// - What is **on its way** is a whole number. A read that lands now may hold it already, and would count it twice.

abstract class _$ItemCounts extends $Notifier<List<LaidChange<int>>> {
  List<LaidChange<int>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<LaidChange<int>>, List<LaidChange<int>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<LaidChange<int>>, List<LaidChange<int>>>,
              List<LaidChange<int>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Counting by hand. The presses of a run, or of a held key, are added up and sent as one change. One request for each
/// item is on its way at a time, except when the window is left or the member signs out: there may be no later.
///
/// The queue belongs to the session, not to a screen: a run is sent when the member leaves the screen, and its answer
/// is still heard. Nothing is sent once the session has ended. A change that fails drops the presses behind it, and is
/// never sent again. The state is the last failure, for `CountNote`.

@ProviderFor(Counting)
final countingProvider = CountingProvider._();

/// Counting by hand. The presses of a run, or of a held key, are added up and sent as one change. One request for each
/// item is on its way at a time, except when the window is left or the member signs out: there may be no later.
///
/// The queue belongs to the session, not to a screen: a run is sent when the member leaves the screen, and its answer
/// is still heard. Nothing is sent once the session has ended. A change that fails drops the presses behind it, and is
/// never sent again. The state is the last failure, for `CountNote`.
final class CountingProvider
    extends $NotifierProvider<Counting, CountProblem?> {
  /// Counting by hand. The presses of a run, or of a held key, are added up and sent as one change. One request for each
  /// item is on its way at a time, except when the window is left or the member signs out: there may be no later.
  ///
  /// The queue belongs to the session, not to a screen: a run is sent when the member leaves the screen, and its answer
  /// is still heard. Nothing is sent once the session has ended. A change that fails drops the presses behind it, and is
  /// never sent again. The state is the last failure, for `CountNote`.
  CountingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'countingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$countingHash();

  @$internal
  @override
  Counting create() => Counting();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CountProblem? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CountProblem?>(value),
    );
  }
}

String _$countingHash() => r'ddf3ddf9ba046100cbeaa9679bafce0f6370b602';

/// Counting by hand. The presses of a run, or of a held key, are added up and sent as one change. One request for each
/// item is on its way at a time, except when the window is left or the member signs out: there may be no later.
///
/// The queue belongs to the session, not to a screen: a run is sent when the member leaves the screen, and its answer
/// is still heard. Nothing is sent once the session has ended. A change that fails drops the presses behind it, and is
/// never sent again. The state is the last failure, for `CountNote`.

abstract class _$Counting extends $Notifier<CountProblem?> {
  CountProblem? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CountProblem?, CountProblem?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CountProblem?, CountProblem?>,
              CountProblem?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
