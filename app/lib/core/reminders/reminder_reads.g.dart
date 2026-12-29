// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reminder_reads.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The tasks to remind of. Their own read, not the one of a screen: a screen drops its answer when it closes.

@ProviderFor(TasksToRemind)
final tasksToRemindProvider = TasksToRemindProvider._();

/// The tasks to remind of. Their own read, not the one of a screen: a screen drops its answer when it closes.
final class TasksToRemindProvider
    extends $NotifierProvider<TasksToRemind, Answer<ReminderTasks>> {
  /// The tasks to remind of. Their own read, not the one of a screen: a screen drops its answer when it closes.
  TasksToRemindProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'tasksToRemindProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$tasksToRemindHash();

  @$internal
  @override
  TasksToRemind create() => TasksToRemind();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<ReminderTasks> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<ReminderTasks>>(value),
    );
  }
}

String _$tasksToRemindHash() => r'37ff7c73e925d09023e98619a52927917fe22ef2';

/// The tasks to remind of. Their own read, not the one of a screen: a screen drops its answer when it closes.

abstract class _$TasksToRemind extends $Notifier<Answer<ReminderTasks>> {
  Answer<ReminderTasks> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<ReminderTasks>, Answer<ReminderTasks>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<ReminderTasks>, Answer<ReminderTasks>>,
              Answer<ReminderTasks>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The lists of things to remind of.

@ProviderFor(ThingsToRemind)
final thingsToRemindProvider = ThingsToRemindProvider._();

/// The lists of things to remind of.
final class ThingsToRemindProvider
    extends $NotifierProvider<ThingsToRemind, Answer<ReminderThings>> {
  /// The lists of things to remind of.
  ThingsToRemindProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'thingsToRemindProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$thingsToRemindHash();

  @$internal
  @override
  ThingsToRemind create() => ThingsToRemind();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<ReminderThings> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<ReminderThings>>(value),
    );
  }
}

String _$thingsToRemindHash() => r'1a2c59a45fabe4e141b6cd5e1a8b8fd50188135f';

/// The lists of things to remind of.

abstract class _$ThingsToRemind extends $Notifier<Answer<ReminderThings>> {
  Answer<ReminderThings> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Answer<ReminderThings>, Answer<ReminderThings>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<ReminderThings>, Answer<ReminderThings>>,
              Answer<ReminderThings>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
