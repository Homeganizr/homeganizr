// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'now_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What is on Now: the server's three lists, in the server's order. The last answer is kept while the member is on
/// another screen, so that coming back shows it at once and reads again behind it.

@ProviderFor(NowTasks)
final nowTasksProvider = NowTasksProvider._();

/// What is on Now: the server's three lists, in the server's order. The last answer is kept while the member is on
/// another screen, so that coming back shows it at once and reads again behind it.
final class NowTasksProvider extends $NotifierProvider<NowTasks, Answer<Now>> {
  /// What is on Now: the server's three lists, in the server's order. The last answer is kept while the member is on
  /// another screen, so that coming back shows it at once and reads again behind it.
  NowTasksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'nowTasksProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$nowTasksHash();

  @$internal
  @override
  NowTasks create() => NowTasks();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<Now> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<Now>>(value),
    );
  }
}

String _$nowTasksHash() => r'981ffa1c7cbe2d5a1d0ee6b49f9ba6162dbe60a4';

/// What is on Now: the server's three lists, in the server's order. The last answer is kept while the member is on
/// another screen, so that coming back shows it at once and reads again behind it.

abstract class _$NowTasks extends $Notifier<Answer<Now>> {
  Answer<Now> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<Now>, Answer<Now>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<Now>, Answer<Now>>,
              Answer<Now>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
