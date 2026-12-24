// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_actions.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What this window asked the server to do with occurrences: done, discard, undo. It belongs to the session, not to a
/// screen: a write goes on after its screen is left, and its task is busy on every screen meanwhile.
///
/// The queries hold only what the server said. The state, [AskedTasks], is laid over that:
///
/// ```dart
/// final lists = ref.watch(taskActionsProvider).overNow(ref.watch(nowTasksProvider));
/// ```
///
/// It has its own overlay and not a `Changes` provider, because an action is more than a change of one list: it shows on
/// two screens at once, a refusal can mean that the task is done or that it is open, and an undo also turns back the
/// occurrence that its action opened.
///
/// A screen does not call [act] and [undo] itself. `UndoWindow` does, which also keeps the row in its place for the
/// undo time.

@ProviderFor(TaskActions)
final taskActionsProvider = TaskActionsProvider._();

/// What this window asked the server to do with occurrences: done, discard, undo. It belongs to the session, not to a
/// screen: a write goes on after its screen is left, and its task is busy on every screen meanwhile.
///
/// The queries hold only what the server said. The state, [AskedTasks], is laid over that:
///
/// ```dart
/// final lists = ref.watch(taskActionsProvider).overNow(ref.watch(nowTasksProvider));
/// ```
///
/// It has its own overlay and not a `Changes` provider, because an action is more than a change of one list: it shows on
/// two screens at once, a refusal can mean that the task is done or that it is open, and an undo also turns back the
/// occurrence that its action opened.
///
/// A screen does not call [act] and [undo] itself. `UndoWindow` does, which also keeps the row in its place for the
/// undo time.
final class TaskActionsProvider
    extends $NotifierProvider<TaskActions, AskedTasks> {
  /// What this window asked the server to do with occurrences: done, discard, undo. It belongs to the session, not to a
  /// screen: a write goes on after its screen is left, and its task is busy on every screen meanwhile.
  ///
  /// The queries hold only what the server said. The state, [AskedTasks], is laid over that:
  ///
  /// ```dart
  /// final lists = ref.watch(taskActionsProvider).overNow(ref.watch(nowTasksProvider));
  /// ```
  ///
  /// It has its own overlay and not a `Changes` provider, because an action is more than a change of one list: it shows on
  /// two screens at once, a refusal can mean that the task is done or that it is open, and an undo also turns back the
  /// occurrence that its action opened.
  ///
  /// A screen does not call [act] and [undo] itself. `UndoWindow` does, which also keeps the row in its place for the
  /// undo time.
  TaskActionsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'taskActionsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$taskActionsHash();

  @$internal
  @override
  TaskActions create() => TaskActions();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AskedTasks value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AskedTasks>(value),
    );
  }
}

String _$taskActionsHash() => r'4d76b161c463158f4f9f3c162594a35a49721cc3';

/// What this window asked the server to do with occurrences: done, discard, undo. It belongs to the session, not to a
/// screen: a write goes on after its screen is left, and its task is busy on every screen meanwhile.
///
/// The queries hold only what the server said. The state, [AskedTasks], is laid over that:
///
/// ```dart
/// final lists = ref.watch(taskActionsProvider).overNow(ref.watch(nowTasksProvider));
/// ```
///
/// It has its own overlay and not a `Changes` provider, because an action is more than a change of one list: it shows on
/// two screens at once, a refusal can mean that the task is done or that it is open, and an undo also turns back the
/// occurrence that its action opened.
///
/// A screen does not call [act] and [undo] itself. `UndoWindow` does, which also keeps the row in its place for the
/// undo time.

abstract class _$TaskActions extends $Notifier<AskedTasks> {
  AskedTasks build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AskedTasks, AskedTasks>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AskedTasks, AskedTasks>,
              AskedTasks,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
