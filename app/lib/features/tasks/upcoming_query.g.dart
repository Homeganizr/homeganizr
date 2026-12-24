// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'upcoming_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What is planned for the next five weeks. The answer goes when the screen closes, so that a list from before what
/// this window did meanwhile never shows again. It gives no `dayOf`: Upcoming does not turn over at midnight while it is
/// in front, and is read again when the window comes back to the front.

@ProviderFor(UpcomingTasks)
final upcomingTasksProvider = UpcomingTasksProvider._();

/// What is planned for the next five weeks. The answer goes when the screen closes, so that a list from before what
/// this window did meanwhile never shows again. It gives no `dayOf`: Upcoming does not turn over at midnight while it is
/// in front, and is read again when the window comes back to the front.
final class UpcomingTasksProvider
    extends $NotifierProvider<UpcomingTasks, Answer<Upcoming>> {
  /// What is planned for the next five weeks. The answer goes when the screen closes, so that a list from before what
  /// this window did meanwhile never shows again. It gives no `dayOf`: Upcoming does not turn over at midnight while it is
  /// in front, and is read again when the window comes back to the front.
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

/// What is planned for the next five weeks. The answer goes when the screen closes, so that a list from before what
/// this window did meanwhile never shows again. It gives no `dayOf`: Upcoming does not turn over at midnight while it is
/// in front, and is read again when the window comes back to the front.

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
