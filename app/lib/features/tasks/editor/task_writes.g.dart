// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'task_writes.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(taskWrites)
final taskWritesProvider = TaskWritesProvider._();

final class TaskWritesProvider
    extends $FunctionalProvider<TaskWrites, TaskWrites, TaskWrites>
    with $Provider<TaskWrites> {
  TaskWritesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'taskWritesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$taskWritesHash();

  @$internal
  @override
  $ProviderElement<TaskWrites> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  TaskWrites create(Ref ref) {
    return taskWrites(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TaskWrites value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TaskWrites>(value),
    );
  }
}

String _$taskWritesHash() => r'53ed714fae14369aaab481b41cf0baadfaf35213';
