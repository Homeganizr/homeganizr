// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upcoming_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What is planned for the next five weeks. The answer goes when the member leaves the screen, so that an old copy never
/// shows on return.

@ProviderFor(UpcomingTasks)
final upcomingTasksProvider = UpcomingTasksProvider._();

/// What is planned for the next five weeks. The answer goes when the member leaves the screen, so that an old copy never
/// shows on return.
final class UpcomingTasksProvider
    extends $NotifierProvider<UpcomingTasks, Answer<Upcoming>> {
  /// What is planned for the next five weeks. The answer goes when the member leaves the screen, so that an old copy never
  /// shows on return.
  UpcomingTasksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'upcomingTasksProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$upcomingTasksHash();

  @$internal
  @override
  UpcomingTasks create() => UpcomingTasks();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<Upcoming> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<Upcoming>>(value),
    );
  }
}

String _$upcomingTasksHash() => r'6637ae79b3b567ede6880cbbda93ccc9f4ce00d0';

/// What is planned for the next five weeks. The answer goes when the member leaves the screen, so that an old copy never
/// shows on return.

abstract class _$UpcomingTasks extends $Notifier<Answer<Upcoming>> {
  Answer<Upcoming> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<Upcoming>, Answer<Upcoming>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<Upcoming>, Answer<Upcoming>>,
              Answer<Upcoming>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
