// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_lists_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Every task of the household: the running ones and the paused ones, each list in the server's order. The last answer
/// is kept, so that a return from the editor shows it at once.

@ProviderFor(TaskLists)
final taskListsProvider = TaskListsProvider._();

/// Every task of the household: the running ones and the paused ones, each list in the server's order. The last answer
/// is kept, so that a return from the editor shows it at once.
final class TaskListsProvider
    extends $NotifierProvider<TaskLists, Answer<TaskList>> {
  /// Every task of the household: the running ones and the paused ones, each list in the server's order. The last answer
  /// is kept, so that a return from the editor shows it at once.
  TaskListsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'taskListsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$taskListsHash();

  @$internal
  @override
  TaskLists create() => TaskLists();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<TaskList> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<TaskList>>(value),
    );
  }
}

String _$taskListsHash() => r'13fd9c1e65e3ef9acd631925dbe4a22944641602';

/// Every task of the household: the running ones and the paused ones, each list in the server's order. The last answer
/// is kept, so that a return from the editor shows it at once.

abstract class _$TaskLists extends $Notifier<Answer<TaskList>> {
  Answer<TaskList> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<TaskList>, Answer<TaskList>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<TaskList>, Answer<TaskList>>,
              Answer<TaskList>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// What this window changed in [TaskLists] and no read has brought back yet: the deleted tasks.

@ProviderFor(TaskListChanges)
final taskListChangesProvider = TaskListChangesProvider._();

/// What this window changed in [TaskLists] and no read has brought back yet: the deleted tasks.
final class TaskListChangesProvider
    extends $NotifierProvider<TaskListChanges, List<LaidChange<TaskList>>> {
  /// What this window changed in [TaskLists] and no read has brought back yet: the deleted tasks.
  TaskListChangesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'taskListChangesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$taskListChangesHash();

  @$internal
  @override
  TaskListChanges create() => TaskListChanges();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LaidChange<TaskList>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LaidChange<TaskList>>>(value),
    );
  }
}

String _$taskListChangesHash() => r'6b376647f3d60ed5108b1c3009ec518675613247';

/// What this window changed in [TaskLists] and no read has brought back yet: the deleted tasks.

abstract class _$TaskListChanges extends $Notifier<List<LaidChange<TaskList>>> {
  List<LaidChange<TaskList>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<List<LaidChange<TaskList>>, List<LaidChange<TaskList>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                List<LaidChange<TaskList>>,
                List<LaidChange<TaskList>>
              >,
              List<LaidChange<TaskList>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
